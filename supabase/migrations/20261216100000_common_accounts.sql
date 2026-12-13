-- Milestone 6, common accounts: a joint bank account imported by several
-- members is one account of the shared space, fed by each member's bank
-- connection.
--
-- * The identity of a bank account is an HMAC of its full IBAN, keyed by a
--   secret kept in Vault: the same IBAN gives the same identity, and the IBAN
--   itself is never stored.
-- * A member marks one of their personal bank accounts as common in a shared
--   space (`share_account`). When a common account of that space has the
--   same identity, the two are merged: transactions the target lacks are
--   moved to it, the others are dropped as duplicates, and the member's
--   connection becomes one more source of the target (`account_sources`).
--   Without an IBAN, a member says explicitly which common account it is
--   (`merge_common_account`); two different IBANs are never merged.
-- * A sync writes every source into the one account: the fingerprints are
--   computed on the target account, so a transaction already imported by
--   another member is skipped.
-- * When a member stops sharing an account, leaves the space or unlinks the
--   bank, their source is detached: the account stays in the space while
--   another member feeds it, and the member's connection imports it again
--   into their personal space (as far back as the bank goes). The last
--   source takes the account back to its personal space with its history.
-- * A personal account cannot be made visible in a space where the same
--   account is already common: it is marked common instead.

-- ---------------------------------------------------------------------------
-- Identity of a bank account
-- ---------------------------------------------------------------------------

select vault.create_secret(
  encode(extensions.gen_random_bytes(32), 'hex'),
  'account_identity_key',
  'HMAC key of the bank account identities (IBAN fingerprints).'
)
where not exists (
  select 1 from vault.secrets where name = 'account_identity_key'
);

-- The identity of an IBAN, or null without one.
create function private.account_identity(p_iban text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(
    extensions.hmac(
      upper(regexp_replace(p_iban, '[^A-Za-z0-9]', '', 'g')),
      d.decrypted_secret,
      'sha256'
    ),
    'hex'
  )
  from vault.decrypted_secrets d
  where d.name = 'account_identity_key'
    and nullif(regexp_replace(coalesce(p_iban, ''), '[^A-Za-z0-9]', '', 'g'),
      '') is not null;
$$;

-- One identity per bank source (connection and provider reference).
create table private.account_identities (
  connection_id uuid not null references public.bank_connections (id)
    on delete cascade,
  provider_account_ref text not null,
  identity text not null,
  primary key (connection_id, provider_account_ref)
);

create function private.set_account_identity(
  p_connection_id uuid,
  p_provider_account_ref text,
  p_iban text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  found_identity text := private.account_identity(p_iban);
begin
  if found_identity is null then
    return;
  end if;
  insert into private.account_identities (
    connection_id, provider_account_ref, identity
  )
  values (p_connection_id, p_provider_account_ref, found_identity)
  on conflict (connection_id, provider_account_ref)
  do update set identity = excluded.identity;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sources of a common account
-- ---------------------------------------------------------------------------

-- The other bank connections feeding an account; the account's own
-- connection is its first source.
create table public.account_sources (
  connection_id uuid not null references public.bank_connections (id)
    on delete cascade,
  provider_account_ref text not null,
  provider_account_uid text,
  account_id uuid not null references public.accounts (id)
    on delete cascade,
  -- The owner of the connection, for the members of the space.
  owner_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (connection_id, provider_account_ref)
);

create index account_sources_account_id_idx
  on public.account_sources (account_id);

-- The identities of an account: its own source's and its other sources'.
create function private.identities_of(p_account_id uuid)
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
  select i.identity
  from public.accounts a
  join private.account_identities i
    on i.connection_id = a.connection_id
    and i.provider_account_ref = a.provider_account_ref
  where a.id = p_account_id
  union
  select i.identity
  from public.account_sources s
  join private.account_identities i
    on i.connection_id = s.connection_id
    and i.provider_account_ref = s.provider_account_ref
  where s.account_id = p_account_id;
$$;

-- Whether p_connection_id feeds p_account_id.
create function private.fed_by(p_account_id uuid, p_connection_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.accounts a
    where a.id = p_account_id and a.connection_id = p_connection_id
  ) or exists (
    select 1 from public.account_sources s
    where s.account_id = p_account_id and s.connection_id = p_connection_id
  );
$$;

-- A new, empty account of a connection in its owner's personal space: the
-- next sync imports it again as far back as the bank goes.
create function private.fresh_personal_account(
  p_connection_id uuid,
  p_provider_account_ref text,
  p_provider_account_uid text,
  p_from public.accounts
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.accounts (
    owner_space_id, connection_id, provider_account_ref, provider_account_uid,
    kind, name, institution_name, iban_masked, currency, is_card
  )
  select s.id, c.id, p_provider_account_ref, p_provider_account_uid,
    (p_from).kind, (p_from).name, c.institution_name, (p_from).iban_masked,
    (p_from).currency, (p_from).is_card
  from public.bank_connections c
  join public.spaces s on s.personal_owner_id = c.owner_id
  where c.id = p_connection_id;
$$;

-- Stops p_connection_id feeding p_account_id. When it is the account's own
-- connection, the oldest other source takes its place; without one, the
-- account goes back to the personal space with its history. With
-- p_keep_copy, the connection then imports the account again in its
-- owner's personal space.
create function private.detach_source(
  p_account_id uuid,
  p_connection_id uuid,
  p_keep_copy boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
  source public.account_sources;
  personal uuid;
begin
  select * into account from public.accounts where id = p_account_id;

  if account.connection_id = p_connection_id then
    select * into source from public.account_sources
    where account_id = p_account_id
    order by created_at, connection_id
    limit 1;

    if not found then
      if p_keep_copy then
        select s.id into personal
        from public.bank_connections c
        join public.spaces s on s.personal_owner_id = c.owner_id
        where c.id = p_connection_id;
        perform private.move_account(p_account_id, personal);
      end if;
      return;
    end if;

    delete from public.account_sources
    where connection_id = source.connection_id
      and provider_account_ref = source.provider_account_ref;
    update public.accounts
    set connection_id = source.connection_id,
        provider_account_ref = source.provider_account_ref,
        provider_account_uid = source.provider_account_uid
    where id = p_account_id;
    if p_keep_copy then
      perform private.fresh_personal_account(
        p_connection_id, account.provider_account_ref,
        account.provider_account_uid, account
      );
    end if;
    return;
  end if;

  delete from public.account_sources
  where account_id = p_account_id and connection_id = p_connection_id
  returning * into source;
  if found and p_keep_copy then
    perform private.fresh_personal_account(
      p_connection_id, source.provider_account_ref,
      source.provider_account_uid, account
    );
  end if;
end;
$$;

-- An unlinked connection hands the accounts it fed to their other sources.
create function private.hand_over_bank_accounts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  account record;
begin
  for account in
    select a.id from public.accounts a
    where a.connection_id = old.id
      and exists (
        select 1 from public.account_sources s where s.account_id = a.id
      )
  loop
    perform private.detach_source(account.id, old.id, false);
  end loop;
  return old;
end;
$$;

create trigger bank_connections_hand_over_accounts
before delete on public.bank_connections
for each row execute function private.hand_over_bank_accounts();

-- Merges p_account_id into p_into, two accounts of the same space: the
-- transactions p_into lacks move to it (with their categories), the others
-- are duplicates and go; the connection of p_account_id becomes a source
-- of p_into.
--
-- Two transactions are the same when they share their bank reference, or
-- else their status, date, amount, currency and label, counted: two
-- identical coffees on one side and one on the other leave two.
create function private.merge_account(p_account_id uuid, p_into uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
  target public.accounts;
begin
  select * into account from public.accounts where id = p_account_id;
  select * into target from public.accounts where id = p_into;

  -- Pending transactions are fetched again by the next sync.
  delete from public.transactions
  where account_id = account.id and status = 'pending';

  delete from public.transactions d
  using public.transactions k
  where d.account_id = account.id
    and k.account_id = target.id
    and d.provider_tx_id is not null
    and k.provider_tx_id = d.provider_tx_id;

  with ranked as (
    select d.id, d.status, d.booked_at, d.amount_cents, d.currency,
      d.raw_label,
      row_number() over (
        partition by d.status, d.booked_at, d.amount_cents, d.currency,
          d.raw_label
        order by d.created_at, d.id
      ) as n
    from public.transactions d
    where d.account_id = account.id
  ),
  counted as (
    select r.*, (
      select count(*) from public.transactions k
      where k.account_id = target.id
        and k.status = r.status
        and k.booked_at = r.booked_at
        and k.amount_cents = r.amount_cents
        and k.currency = r.currency
        and k.raw_label = r.raw_label
    ) as present
    from ranked r
  )
  -- Same fingerprint as a sync of the target would give (see sync.ts).
  update public.transactions u
  set account_id = target.id,
      fingerprint = encode(sha256(convert_to(concat_ws('|',
        target.id, c.status, to_char(c.booked_at, 'YYYY-MM-DD'), c.amount_cents, c.currency,
        c.raw_label, c.n - 1), 'UTF8')), 'hex')
  from counted c
  where u.id = c.id and c.n > c.present;

  delete from public.transactions where account_id = account.id;

  insert into public.account_sources (
    connection_id, provider_account_ref, provider_account_uid, account_id,
    owner_id
  )
  select account.connection_id, account.provider_account_ref,
    account.provider_account_uid, target.id, c.owner_id
  from public.bank_connections c
  where c.id = account.connection_id;

  if account.balance_at is not null
    and (target.balance_at is null or account.balance_at > target.balance_at)
  then
    update public.accounts
    set balance_cents = account.balance_cents,
        balance_type = account.balance_type,
        balance_at = account.balance_at,
        expected_balance_cents = account.expected_balance_cents
    where id = target.id;
  end if;
  update public.accounts
  set currency = coalesce(target.currency, account.currency)
  where id = target.id;

  update public.savings_goals set account_id = target.id
  where account_id = account.id and space_id = target.owner_space_id;

  delete from public.accounts where id = account.id;
  perform private.refresh_account_transactions(target.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Member actions
-- ---------------------------------------------------------------------------

-- Marks a personal bank account of the caller as common in p_space_id; when
-- a common account there has the same identity, merges into it. Returns
-- the id of the common account.
create function public.share_account(p_account_id uuid, p_space_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  same uuid;
begin
  if not exists (
    select 1
    from public.accounts a
    join public.bank_connections c on c.id = a.connection_id
    join public.spaces s on s.id = a.owner_space_id
    where a.id = p_account_id
      and c.owner_id = me
      and s.personal_owner_id = me
  ) then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) or not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;

  select a.id into same
  from public.accounts a
  where a.owner_space_id = p_space_id
    and a.connection_id is not null
    and exists (
      select 1 from private.identities_of(a.id) i
      where i in (select private.identities_of(p_account_id))
    )
  order by a.created_at, a.id
  limit 1;

  perform private.move_account(p_account_id, p_space_id);
  if same is null then
    return p_account_id;
  end if;
  perform private.merge_account(p_account_id, same);
  return same;
end;
$$;

-- Says that p_account_id, a common account the caller's bank feeds, is the
-- same account as p_into, another common bank account of its space: for
-- accounts without an IBAN. Two different IBANs, currencies or account
-- types are refused.
create function public.merge_common_account(
  p_account_id uuid,
  p_into uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
  target public.accounts;
begin
  select a.* into account
  from public.accounts a
  join public.bank_connections c on c.id = a.connection_id
  join public.spaces s on s.id = a.owner_space_id
  where a.id = p_account_id
    and c.owner_id = (select auth.uid())
    and s.kind = 'shared';
  if not found then
    raise exception 'account not found' using errcode = '42501';
  end if;
  select * into target from public.accounts
  where id = p_into
    and owner_space_id = account.owner_space_id
    and connection_id is not null
    and id <> account.id;
  if not found then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if private.fed_by(target.id, account.connection_id)
    or exists (
      select 1 from public.account_sources s
      where s.account_id = account.id
    )
    or account.is_card <> target.is_card
    or account.currency <> target.currency
    or (
      exists (select 1 from private.identities_of(account.id))
      and exists (select 1 from private.identities_of(target.id))
      and not exists (
        select 1 from private.identities_of(account.id) i
        where i in (select private.identities_of(target.id))
      )
    )
  then
    raise exception 'these are different accounts' using errcode = '22023';
  end if;
  perform private.merge_account(account.id, target.id);
end;
$$;

-- Stops the caller's bank feeding p_account_id, a common account: the
-- account stays in its space while another member feeds it, and the
-- caller's bank imports it again in their personal space.
create function public.unshare_account(p_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  source record;
  detached boolean := false;
begin
  for source in
    select c.id
    from public.bank_connections c
    join public.accounts a on a.id = p_account_id
    join public.spaces s on s.id = a.owner_space_id
    where c.owner_id = (select auth.uid())
      and s.kind = 'shared'
      and private.fed_by(a.id, c.id)
  loop
    perform private.detach_source(p_account_id, source.id, true);
    detached := true;
  end loop;
  if not detached then
    raise exception 'account not found' using errcode = '42501';
  end if;
end;
$$;

-- Bank accounts are shared with share_account and unshare_account; this
-- moves manual accounts only.
create or replace function public.move_account(
  p_account_id uuid,
  p_space_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
begin
  select * into account from public.accounts where id = p_account_id;
  if not found
    or account.connection_id is not null
    or not public.is_space_member(account.owner_space_id)
  then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if account.owner_space_id <> p_space_id then
    perform private.move_account(p_account_id, p_space_id);
  end if;
end;
$$;

-- Re-created: an account already common in the space is not shown there
-- a second time.
create or replace function public.set_account_visibility(
  p_account_id uuid,
  p_space_id uuid,
  p_level public.account_visibility
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id
    where a.id = p_account_id
      and s.personal_owner_id = (select auth.uid())
  ) then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) or not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;

  if p_level is null then
    delete from public.account_visibilities
    where account_id = p_account_id and space_id = p_space_id;
    return;
  end if;
  if exists (
    select 1 from public.accounts a
    where a.owner_space_id = p_space_id
      and exists (
        select 1 from private.identities_of(a.id) i
        where i in (select private.identities_of(p_account_id))
      )
  ) then
    raise exception 'this account is already common in the space'
      using errcode = '22023';
  end if;
  insert into public.account_visibilities (account_id, space_id, level)
  values (p_account_id, p_space_id, p_level)
  on conflict (account_id, space_id)
  do update set level = excluded.level, updated_at = now();
end;
$$;

-- Re-created: the leaver's bank stops feeding the common accounts; they stay
-- in the space while another member feeds them.
create or replace function public.leave_space(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  personal uuid;
  source record;
  request record;
begin
  if not public.is_space_member(p_space_id) or not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  select s.id into personal from public.spaces s
  where s.personal_owner_id = me;

  delete from public.account_visibilities v
  using public.accounts a
  where a.id = v.account_id
    and a.owner_space_id = personal
    and v.space_id = p_space_id;

  for source in
    select a.id as account_id, a.connection_id
    from public.accounts a
    join public.bank_connections c on c.id = a.connection_id
    where a.owner_space_id = p_space_id and c.owner_id = me
    union all
    select s.account_id, s.connection_id
    from public.account_sources s
    join public.accounts a on a.id = s.account_id
    where a.owner_space_id = p_space_id and s.owner_id = me
  loop
    perform private.detach_source(source.account_id, source.connection_id,
      true);
  end loop;

  delete from public.space_request_votes v
  using public.space_requests r
  where r.id = v.request_id and r.space_id = p_space_id
    and r.status = 'pending' and v.user_id = me;
  delete from public.space_members
  where space_id = p_space_id and user_id = me;

  if not exists (
    select 1 from public.space_members where space_id = p_space_id
  ) then
    delete from public.spaces where id = p_space_id;
    return;
  end if;

  update public.space_members set role = 'owner'
  where space_id = p_space_id
    and user_id = (
      select m.user_id from public.space_members m
      where m.space_id = p_space_id
      order by m.joined_at, m.user_id
      limit 1
    )
    and not exists (
      select 1 from public.space_members o
      where o.space_id = p_space_id and o.role = 'owner'
    );

  for request in
    select r.id from public.space_requests r
    where r.space_id = p_space_id and r.status = 'pending'
    order by r.created_at
  loop
    perform private.settle_request(request.id);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bank writes (service_role)
-- ---------------------------------------------------------------------------

drop function public.bank_upsert_account(
  uuid, text, text, text, public.account_kind, text, text, boolean
);

-- Inserts or refreshes an account of a connection, in its owner's personal
-- space, or the source it is of a common account. Never overwrites the name
-- or the kind chosen by the user. p_iban only sets the identity.
create function public.bank_upsert_account(
  p_connection_id uuid,
  p_provider_account_ref text,
  p_provider_account_uid text,
  p_name text,
  p_kind public.account_kind,
  p_iban_masked text,
  p_currency text,
  p_is_card boolean default false,
  p_iban text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  account_id uuid;
begin
  update public.account_sources s
  set provider_account_uid = p_provider_account_uid
  where s.connection_id = p_connection_id
    and s.provider_account_ref = p_provider_account_ref
  returning s.account_id into account_id;

  if account_id is null then
    insert into public.accounts (
      owner_space_id, connection_id, provider_account_ref,
      provider_account_uid, kind, name, institution_name, iban_masked,
      currency, is_card
    )
    select s.id, c.id, p_provider_account_ref, p_provider_account_uid,
      p_kind, left(btrim(p_name), 100), left(c.institution_name, 100),
      p_iban_masked, p_currency, coalesce(p_is_card, false)
    from public.bank_connections c
    join public.spaces s on s.personal_owner_id = c.owner_id
    where c.id = p_connection_id
    on conflict (connection_id, provider_account_ref) do update
    set provider_account_uid = excluded.provider_account_uid,
        iban_masked = excluded.iban_masked,
        currency = coalesce(excluded.currency, public.accounts.currency),
        is_card = excluded.is_card
    returning id into account_id;
  end if;

  if account_id is null then
    raise exception 'connection not found' using errcode = '42501';
  end if;
  perform private.set_account_identity(
    p_connection_id, p_provider_account_ref, p_iban
  );
  return account_id;
end;
$$;

-- The accounts a connection feeds, with the provider id to fetch them by:
-- its own accounts and those it is a source of. `identified` says whether
-- the identity (IBAN fingerprint) is known.
create function public.bank_connection_accounts(p_connection_id uuid)
returns table (id uuid, uid text, name text, identified boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select a.id, a.provider_account_uid, a.name,
    exists (
      select 1 from private.account_identities i
      where i.connection_id = a.connection_id
        and i.provider_account_ref = a.provider_account_ref
    )
  from public.accounts a
  where a.connection_id = p_connection_id
    and a.provider_account_uid is not null
  union all
  select s.account_id, s.provider_account_uid, a.name,
    exists (
      select 1 from private.account_identities i
      where i.connection_id = s.connection_id
        and i.provider_account_ref = s.provider_account_ref
    )
  from public.account_sources s
  join public.accounts a on a.id = s.account_id
  where s.connection_id = p_connection_id
    and s.provider_account_uid is not null;
$$;

-- Sets the identity of an account of a connection fetched by p_account_uid.
create function public.bank_set_account_iban(
  p_connection_id uuid,
  p_account_uid text,
  p_iban text
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.set_account_identity(p_connection_id, ref, p_iban)
  from (
    select a.provider_account_ref as ref from public.accounts a
    where a.connection_id = p_connection_id
      and a.provider_account_uid = p_account_uid
    union all
    select s.provider_account_ref from public.account_sources s
    where s.connection_id = p_connection_id
      and s.provider_account_uid = p_account_uid
  ) refs;
$$;

-- Re-created: a card and its current account may now be fed through
-- different connections; a card matches the accounts p_connection_id feeds.
create or replace function private.match_card_mirrors(p_connection_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  card record;
  target uuid;
begin
  for card in
    select t.id, t.amount_cents, t.booked_at
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where private.fed_by(a.id, p_connection_id)
      and a.is_card
      and t.mirror_of is null
    order by t.booked_at, t.id
  loop
    select t.id into target
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where private.fed_by(a.id, p_connection_id)
      and not a.is_card
      and t.amount_cents = card.amount_cents
      and abs(t.booked_at - card.booked_at) <= 3
      and not exists (
        select 1 from public.transactions m where m.mirror_of = t.id
      )
    order by abs(t.booked_at - card.booked_at), t.booked_at, t.id
    limit 1;

    if target is not null then
      update public.transactions set mirror_of = target where id = card.id;
      delete from public.transaction_splits where transaction_id = card.id;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- RLS, grants, realtime
-- ---------------------------------------------------------------------------

alter table private.account_identities enable row level security;
alter table public.account_sources enable row level security;

create policy account_sources_select_member on public.account_sources
for select to authenticated
using (
  exists (
    select 1 from public.accounts a
    where a.id = account_id and public.is_space_member(a.owner_space_id)
  )
);

revoke all on private.account_identities from public, anon, authenticated;
revoke all on public.account_sources from public, anon, authenticated;
grant select (account_id, owner_id, created_at) on public.account_sources
  to authenticated;
grant all on public.account_sources to service_role;

revoke execute on function
  private.account_identity(text),
  private.set_account_identity(uuid, text, text),
  private.identities_of(uuid),
  private.fed_by(uuid, uuid),
  private.fresh_personal_account(uuid, text, text, public.accounts),
  private.detach_source(uuid, uuid, boolean),
  private.hand_over_bank_accounts(),
  private.merge_account(uuid, uuid)
from public, anon, authenticated;

revoke execute on function
  public.share_account(uuid, uuid),
  public.merge_common_account(uuid, uuid),
  public.unshare_account(uuid)
from public, anon;

grant execute on function
  public.share_account(uuid, uuid),
  public.merge_common_account(uuid, uuid),
  public.unshare_account(uuid)
to authenticated;

revoke execute on function
  public.bank_upsert_account(
    uuid, text, text, text, public.account_kind, text, text, boolean, text
  ),
  public.bank_connection_accounts(uuid),
  public.bank_set_account_iban(uuid, text, text)
from public, anon, authenticated;

grant execute on function
  public.bank_upsert_account(
    uuid, text, text, text, public.account_kind, text, text, boolean, text
  ),
  public.bank_connection_accounts(uuid),
  public.bank_set_account_iban(uuid, text, text)
to service_role;

alter publication supabase_realtime add table public.account_sources;
