-- Milestone 2: bank connections, accounts (synced and manual), transactions,
-- sync runs and the net worth view.
--
-- Security model, as in milestone 1:
-- * RLS on every table; `anon` gets nothing.
-- * Clients only read. Manual accounts are written through SECURITY DEFINER
--   RPCs that check membership.
-- * Everything coming from the bank is written by the Edge Functions, through
--   RPCs that only `service_role` may execute.
-- * The provider session id (a bearer credential together with the app key)
--   lives in Vault, referenced from a table in the unexposed `private` schema.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

create type public.account_kind as enum ('checking', 'savings', 'investment');

create type public.bank_connection_status as enum (
  'active',
  'expired',
  'revoked',
  'error'
);

create type public.transaction_status as enum ('pending', 'booked');

create type public.bank_sync_trigger as enum ('link', 'manual', 'scheduled');

create type public.bank_sync_status as enum ('running', 'succeeded', 'failed');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.bank_connections (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  -- Provider key, `enable_banking` in V1.
  provider text not null,
  institution_name text not null,
  institution_country text not null check (institution_country ~ '^[A-Z]{2}$'),
  consent_expires_at timestamptz not null,
  status public.bank_connection_status not null default 'active',
  last_synced_at timestamptz,
  -- Technical error code of the last failed sync, never shown verbatim.
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.bank_connections is
  'One consent given to a bank through a provider. The provider session id '
  'is stored in Vault (private.bank_connection_sessions).';

create index bank_connections_owner_id_idx
  on public.bank_connections (owner_id);

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  -- The personal space for a personal account, a shared space for a joint
  -- account (milestone 6).
  owner_space_id uuid not null references public.spaces (id) on delete cascade,
  -- Null for a manual account.
  connection_id uuid references public.bank_connections (id)
    on delete cascade,
  -- Stable provider reference of the account (identification hash), kept
  -- across reconnections.
  provider_account_ref text,
  -- Provider id of the account in the current session.
  provider_account_uid text,
  kind public.account_kind not null,
  name text not null check (length(btrim(name)) between 1 and 100),
  institution_name text check (
    institution_name is null or length(btrim(institution_name)) between 1 and 100
  ),
  iban_masked text,
  currency text not null default 'EUR' check (currency ~ '^[A-Z]{3}$'),
  balance_cents bigint not null default 0,
  -- ISO 20022 balance type chosen for a synced account (CLBD, ITAV...).
  balance_type text,
  -- When the balance was last known to be right: sync time, or the moment a
  -- manual balance was typed.
  balance_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint accounts_bank_shape check (
    (
      connection_id is null
      and provider_account_ref is null
      and provider_account_uid is null
    )
    or (connection_id is not null and provider_account_ref is not null)
  ),
  constraint accounts_provider_ref_unique
    unique (connection_id, provider_account_ref)
);

create index accounts_owner_space_id_idx on public.accounts (owner_space_id);

create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references public.accounts (id) on delete cascade,
  -- Bank reference when the bank gives a stable one.
  provider_tx_id text,
  -- Hash of (account, date, amount, label, rank among identical ones).
  fingerprint text not null,
  booked_at date not null,
  value_at date,
  amount_cents bigint not null,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  raw_label text not null default '',
  counterparty text,
  status public.transaction_status not null,
  created_at timestamptz not null default now(),
  constraint transactions_fingerprint_unique unique (account_id, fingerprint)
);

create unique index transactions_provider_tx_id_unique
  on public.transactions (account_id, provider_tx_id)
  where provider_tx_id is not null;

create index transactions_account_booked_idx
  on public.transactions (account_id, booked_at desc);

create table public.bank_sync_runs (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.bank_connections (id)
    on delete cascade,
  trigger public.bank_sync_trigger not null,
  status public.bank_sync_status not null default 'running',
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  error text,
  -- What the bank returned (account types, balance types, history depth):
  -- the per-bank capability check of milestone 2.
  report jsonb
);

create index bank_sync_runs_connection_started_idx
  on public.bank_sync_runs (connection_id, started_at desc);

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.bank_connection_sessions (
  connection_id uuid primary key
    references public.bank_connections (id) on delete cascade,
  vault_secret_id uuid not null
);

-- Pending consent flows: the `state` sent to the bank, bound to the user.
create table private.bank_auth_requests (
  state uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  -- Set when reconnecting an existing connection.
  connection_id uuid references public.bank_connections (id) on delete cascade,
  institution_name text not null,
  institution_country text not null,
  created_at timestamptz not null default now()
);

alter table private.bank_connection_sessions enable row level security;
alter table private.bank_auth_requests enable row level security;

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

create trigger bank_connections_set_updated_at
before update on public.bank_connections
for each row execute function public.set_updated_at();

create trigger accounts_set_updated_at
before update on public.accounts
for each row execute function public.set_updated_at();

-- Removes the Vault secret together with its connection.
create function private.delete_bank_session_secret()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from vault.secrets where id = old.vault_secret_id;
  return old;
end;
$$;

create trigger bank_connection_sessions_delete_secret
after delete on private.bank_connection_sessions
for each row execute function private.delete_bank_session_secret();

-- ---------------------------------------------------------------------------
-- Access helpers
-- ---------------------------------------------------------------------------

-- Milestone 2 rule: members of the account's space. Milestone 6 adds the
-- per-space visibility levels of personal accounts.
create function public.can_see_account(target_account_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.accounts a
    join public.space_members m on m.space_id = a.owner_space_id
    where a.id = target_account_id
      and m.user_id = (select auth.uid())
  );
$$;

revoke execute on function public.can_see_account(uuid) from public, anon;
grant execute on function public.can_see_account(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Manual accounts (client RPCs)
-- ---------------------------------------------------------------------------

create function public.create_manual_account(
  p_space_id uuid,
  p_name text,
  p_kind public.account_kind,
  p_balance_cents bigint,
  p_currency text default 'EUR',
  p_institution_name text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_id uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;

  insert into public.accounts (
    owner_space_id, kind, name, institution_name, currency, balance_cents,
    balance_at
  )
  values (
    p_space_id, p_kind, btrim(p_name), nullif(btrim(p_institution_name), ''),
    p_currency, p_balance_cents, now()
  )
  returning id into new_id;

  return new_id;
end;
$$;

-- Locks a manual account the caller may edit, or raises.
create function private.lock_manual_account(target_account_id uuid)
returns public.accounts
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.accounts;
begin
  select * into target from public.accounts
  where id = target_account_id
  for update;

  if not found or not public.is_space_member(target.owner_space_id) then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if target.connection_id is not null then
    raise exception 'account is synced from a bank' using errcode = '22023';
  end if;
  return target;
end;
$$;

revoke execute on function private.lock_manual_account(uuid)
  from public, anon, authenticated;

create function public.update_manual_account(
  p_account_id uuid,
  p_name text,
  p_kind public.account_kind,
  p_balance_cents bigint,
  p_institution_name text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.accounts;
begin
  target := private.lock_manual_account(p_account_id);

  update public.accounts
  set name = btrim(p_name),
      kind = p_kind,
      institution_name = nullif(btrim(p_institution_name), ''),
      balance_cents = p_balance_cents,
      balance_at = case
        when target.balance_cents is distinct from p_balance_cents then now()
        else target.balance_at
      end
  where id = p_account_id;
end;
$$;

create function public.delete_manual_account(p_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.lock_manual_account(p_account_id);
  delete from public.accounts where id = p_account_id;
end;
$$;

-- Any account, synced or manual: the bank's guess can be wrong.
create function public.set_account_kind(
  p_account_id uuid,
  p_kind public.account_kind
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.accounts a
  set kind = p_kind
  where a.id = p_account_id
    and public.is_space_member(a.owner_space_id);

  if not found then
    raise exception 'account not found' using errcode = '42501';
  end if;
end;
$$;

revoke execute on function
  public.create_manual_account(uuid, text, public.account_kind, bigint, text, text),
  public.update_manual_account(uuid, text, public.account_kind, bigint, text),
  public.delete_manual_account(uuid),
  public.set_account_kind(uuid, public.account_kind)
from public, anon;

grant execute on function
  public.create_manual_account(uuid, text, public.account_kind, bigint, text, text),
  public.update_manual_account(uuid, text, public.account_kind, bigint, text),
  public.delete_manual_account(uuid),
  public.set_account_kind(uuid, public.account_kind)
to authenticated;

-- ---------------------------------------------------------------------------
-- Bank data (service_role RPCs, called by the Edge Functions)
-- ---------------------------------------------------------------------------

-- Starts a consent flow; returns the `state` to send to the bank.
create function public.bank_create_auth_request(
  p_owner_id uuid,
  p_institution_name text,
  p_institution_country text,
  p_connection_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_state uuid;
begin
  if p_connection_id is not null and not exists (
    select 1 from public.bank_connections
    where id = p_connection_id and owner_id = p_owner_id
  ) then
    raise exception 'connection not found' using errcode = '42501';
  end if;

  delete from private.bank_auth_requests
  where created_at < now() - interval '1 day';

  insert into private.bank_auth_requests (
    owner_id, connection_id, institution_name, institution_country
  )
  values (p_owner_id, p_connection_id, p_institution_name, p_institution_country)
  returning state into new_state;

  return new_state;
end;
$$;

-- Consumes a `state` returned by the bank. Valid once, for one hour, and only
-- for the user who started the flow.
create function public.bank_consume_auth_request(
  p_state uuid,
  p_owner_id uuid
)
returns table (
  connection_id uuid,
  institution_name text,
  institution_country text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  consumed private.bank_auth_requests;
begin
  delete from private.bank_auth_requests r
  where r.state = p_state
    and r.owner_id = p_owner_id
    and r.created_at > now() - interval '1 hour'
  returning r.* into consumed;

  if consumed.state is null then
    raise exception 'unknown or expired state' using errcode = '42501';
  end if;

  connection_id := consumed.connection_id;
  institution_name := consumed.institution_name;
  institution_country := consumed.institution_country;
  return next;
end;
$$;

-- Creates a connection, or renews it after a reconnection.
create function public.bank_save_connection(
  p_owner_id uuid,
  p_connection_id uuid,
  p_provider text,
  p_session_id text,
  p_institution_name text,
  p_institution_country text,
  p_consent_expires_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_id uuid := p_connection_id;
  secret_id uuid;
begin
  if target_id is null then
    insert into public.bank_connections (
      owner_id, provider, institution_name, institution_country,
      consent_expires_at
    )
    values (
      p_owner_id, p_provider, p_institution_name, p_institution_country,
      p_consent_expires_at
    )
    returning id into target_id;

    secret_id := vault.create_secret(
      p_session_id,
      'bank_session_' || target_id::text,
      'Provider session of a bank connection'
    );
    insert into private.bank_connection_sessions (connection_id, vault_secret_id)
    values (target_id, secret_id);
  else
    update public.bank_connections
    set provider = p_provider,
        consent_expires_at = p_consent_expires_at,
        status = 'active',
        last_error = null
    where id = target_id and owner_id = p_owner_id;

    if not found then
      raise exception 'connection not found' using errcode = '42501';
    end if;

    select s.vault_secret_id into secret_id
    from private.bank_connection_sessions s
    where s.connection_id = target_id;

    perform vault.update_secret(secret_id, p_session_id);
  end if;

  return target_id;
end;
$$;

create function public.bank_session_id(p_connection_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select d.decrypted_secret
  from private.bank_connection_sessions s
  join vault.decrypted_secrets d on d.id = s.vault_secret_id
  where s.connection_id = p_connection_id;
$$;

-- Deletes a connection with its accounts and transactions (and, by trigger,
-- its Vault secret). The Edge Function revokes the consent first.
create function public.bank_delete_connection(
  p_connection_id uuid,
  p_owner_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.bank_connections
  where id = p_connection_id and owner_id = p_owner_id;

  if not found then
    raise exception 'connection not found' using errcode = '42501';
  end if;
end;
$$;

-- Inserts or refreshes an account of a connection, in its owner's personal
-- space. Never overwrites the name or the kind chosen by the user.
create function public.bank_upsert_account(
  p_connection_id uuid,
  p_provider_account_ref text,
  p_provider_account_uid text,
  p_name text,
  p_kind public.account_kind,
  p_iban_masked text,
  p_currency text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  account_id uuid;
begin
  insert into public.accounts (
    owner_space_id, connection_id, provider_account_ref, provider_account_uid,
    kind, name, institution_name, iban_masked, currency
  )
  select s.id, c.id, p_provider_account_ref, p_provider_account_uid,
    p_kind, left(btrim(p_name), 100), left(c.institution_name, 100),
    p_iban_masked, p_currency
  from public.bank_connections c
  join public.spaces s on s.personal_owner_id = c.owner_id
  where c.id = p_connection_id
  on conflict (connection_id, provider_account_ref) do update
  set provider_account_uid = excluded.provider_account_uid,
      iban_masked = excluded.iban_masked,
      currency = excluded.currency
  returning id into account_id;

  if account_id is null then
    raise exception 'connection not found' using errcode = '42501';
  end if;
  return account_id;
end;
$$;

create function public.bank_set_account_balance(
  p_account_id uuid,
  p_balance_cents bigint,
  p_balance_type text,
  p_balance_at timestamptz
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.accounts
  set balance_cents = p_balance_cents,
      balance_type = p_balance_type,
      balance_at = p_balance_at
  where id = p_account_id and connection_id is not null;
$$;

-- Stores fetched transactions. Pending ones in the fetched range are replaced
-- by what the bank returns now (booked or still pending); duplicates are
-- skipped by bank id, else by fingerprint.
create function public.bank_ingest_transactions(
  p_account_id uuid,
  p_since date,
  p_transactions jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted integer;
begin
  delete from public.transactions t
  where t.account_id = p_account_id
    and t.status = 'pending'
    and (p_since is null or t.booked_at >= p_since);

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status
  )
  select p_account_id, x.provider_tx_id, x.fingerprint, x.booked_at,
    x.value_at, x.amount_cents, x.currency, coalesce(x.raw_label, ''),
    x.counterparty, x.status
  from jsonb_to_recordset(p_transactions) as x (
    provider_tx_id text,
    fingerprint text,
    booked_at date,
    value_at date,
    amount_cents bigint,
    currency text,
    raw_label text,
    counterparty text,
    status public.transaction_status
  )
  on conflict do nothing;

  get diagnostics inserted = row_count;
  return inserted;
end;
$$;

-- PSD2 allows four unattended accesses per account and per day; Zeni keeps
-- every connection under that budget, all triggers included.
create function public.bank_begin_sync(
  p_connection_id uuid,
  p_trigger public.bank_sync_trigger
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  run_id uuid;
begin
  -- Serializes concurrent syncs of the same connection.
  perform 1 from public.bank_connections
  where id = p_connection_id
  for update;

  if not found then
    raise exception 'connection not found' using errcode = '42501';
  end if;

  if (
    select count(*) from public.bank_sync_runs r
    where r.connection_id = p_connection_id
      and r.started_at >= date_trunc('day', now())
  ) >= 4 then
    raise exception 'daily sync limit reached' using errcode = 'Z0429';
  end if;

  insert into public.bank_sync_runs (connection_id, trigger)
  values (p_connection_id, p_trigger)
  returning id into run_id;

  return run_id;
end;
$$;

create function public.bank_finish_sync(
  p_run_id uuid,
  p_succeeded boolean,
  p_error text default null,
  p_report jsonb default null,
  p_connection_status public.bank_connection_status default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_connection_id uuid;
begin
  update public.bank_sync_runs
  set status = case when p_succeeded then 'succeeded' else 'failed' end::public.bank_sync_status,
      finished_at = now(),
      error = p_error,
      report = p_report
  where id = p_run_id
  returning connection_id into target_connection_id;

  update public.bank_connections
  set last_synced_at = case when p_succeeded then now() else last_synced_at end,
      last_error = case when p_succeeded then null else p_error end,
      status = coalesce(p_connection_status, status)
  where id = target_connection_id;
end;
$$;

revoke execute on function
  public.bank_create_auth_request(uuid, text, text, uuid),
  public.bank_consume_auth_request(uuid, uuid),
  public.bank_save_connection(uuid, uuid, text, text, text, text, timestamptz),
  public.bank_session_id(uuid),
  public.bank_delete_connection(uuid, uuid),
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text),
  public.bank_set_account_balance(uuid, bigint, text, timestamptz),
  public.bank_ingest_transactions(uuid, date, jsonb),
  public.bank_begin_sync(uuid, public.bank_sync_trigger),
  public.bank_finish_sync(uuid, boolean, text, jsonb, public.bank_connection_status)
from public, anon, authenticated;

grant execute on function
  public.bank_create_auth_request(uuid, text, text, uuid),
  public.bank_consume_auth_request(uuid, uuid),
  public.bank_save_connection(uuid, uuid, text, text, text, text, timestamptz),
  public.bank_session_id(uuid),
  public.bank_delete_connection(uuid, uuid),
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text),
  public.bank_set_account_balance(uuid, bigint, text, timestamptz),
  public.bank_ingest_transactions(uuid, date, jsonb),
  public.bank_begin_sync(uuid, public.bank_sync_trigger),
  public.bank_finish_sync(uuid, boolean, text, jsonb, public.bank_connection_status)
to service_role;

-- ---------------------------------------------------------------------------
-- Net worth
-- ---------------------------------------------------------------------------

-- Totals of the accounts visible to the caller, by kind and currency.
create view public.v_net_worth
with (security_invoker = true)
as
select
  a.kind,
  a.currency,
  sum(a.balance_cents)::bigint as balance_cents,
  count(*)::integer as account_count
from public.accounts a
group by a.kind, a.currency;

-- ---------------------------------------------------------------------------
-- Privileges (defense in depth on top of RLS)
-- ---------------------------------------------------------------------------

revoke all on public.bank_connections, public.accounts, public.transactions,
  public.bank_sync_runs, public.v_net_worth
from anon, authenticated;

grant select on public.bank_connections, public.accounts, public.transactions,
  public.bank_sync_runs, public.v_net_worth
to authenticated;

grant select on public.bank_connections, public.accounts, public.transactions,
  public.bank_sync_runs
to service_role;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.bank_connections enable row level security;
alter table public.accounts enable row level security;
alter table public.transactions enable row level security;
alter table public.bank_sync_runs enable row level security;

create policy bank_connections_select_own on public.bank_connections
for select to authenticated
using (owner_id = (select auth.uid()));

create policy accounts_select_member on public.accounts
for select to authenticated
using (public.is_space_member(owner_space_id));

create policy transactions_select_visible on public.transactions
for select to authenticated
using (public.can_see_account(account_id));

create policy bank_sync_runs_select_own on public.bank_sync_runs
for select to authenticated
using (
  exists (
    select 1 from public.bank_connections c
    where c.id = connection_id and c.owner_id = (select auth.uid())
  )
);
