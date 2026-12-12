-- No currency is assumed for a bank account: when the bank gives none (or
-- XXX), it stays unknown until a balance or the transactions carry one.
-- Accounts with an unknown currency are left out of the net worth and are not
-- shown by the app.

alter table public.accounts
  alter column currency drop default,
  alter column currency drop not null,
  add constraint accounts_currency_known_for_manual
    check (currency is not null or connection_id is not null);

-- Re-created to keep a known currency when the bank still gives none.
drop function public.bank_upsert_account(
  uuid, text, text, text, public.account_kind, text, text, boolean
);

-- Inserts or refreshes an account of a connection, in its owner's personal
-- space. Never overwrites the name or the kind chosen by the user.
create function public.bank_upsert_account(
  p_connection_id uuid,
  p_provider_account_ref text,
  p_provider_account_uid text,
  p_name text,
  p_kind public.account_kind,
  p_iban_masked text,
  p_currency text,
  p_is_card boolean default false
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
    kind, name, institution_name, iban_masked, currency, is_card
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

  if account_id is null then
    raise exception 'connection not found' using errcode = '42501';
  end if;
  return account_id;
end;
$$;

-- Sets the currency of a synced account, learnt from its transactions.
create function public.bank_set_account_currency(
  p_account_id uuid,
  p_currency text
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.accounts
  set currency = p_currency
  where id = p_account_id
    and connection_id is not null
    and p_currency ~ '^[A-Z]{3}$'
    and p_currency <> 'XXX';
$$;

revoke execute on function
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text, boolean),
  public.bank_set_account_currency(uuid, text)
from public, anon, authenticated;

grant execute on function
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text, boolean),
  public.bank_set_account_currency(uuid, text)
to service_role;

-- Totals of the accounts visible to the caller, by kind and currency; cards
-- and accounts whose currency is still unknown are left out.
create or replace view public.v_net_worth
with (security_invoker = true)
as
select
  a.kind,
  a.currency,
  sum(a.balance_cents)::bigint as balance_cents,
  count(*)::integer as account_count
from public.accounts a
where not a.is_card and a.currency is not null
group by a.kind, a.currency;
