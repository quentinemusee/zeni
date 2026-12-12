-- Some banks (Boursorama) expose each payment card as an account (ISO 20022
-- cash account type CARD): its "balance" is the spending not yet debited from
-- the current account. Cards are kept for their transactions but hidden from
-- the accounts list and left out of the net worth.

alter table public.accounts
  add column is_card boolean not null default false;

comment on column public.accounts.is_card is
  'A payment card exposed as an account: kept for its transactions, hidden from the accounts list and the net worth.';

drop function public.bank_upsert_account(
  uuid, text, text, text, public.account_kind, text, text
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
      currency = excluded.currency,
      is_card = excluded.is_card
  returning id into account_id;

  if account_id is null then
    raise exception 'connection not found' using errcode = '42501';
  end if;
  return account_id;
end;
$$;

revoke execute on function
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text, boolean)
from public, anon, authenticated;

grant execute on function
  public.bank_upsert_account(uuid, text, text, text, public.account_kind, text, text, boolean)
to service_role;

-- Totals of the accounts visible to the caller, by kind and currency; cards
-- are left out.
create or replace view public.v_net_worth
with (security_invoker = true)
as
select
  a.kind,
  a.currency,
  sum(a.balance_cents)::bigint as balance_cents,
  count(*)::integer as account_count
from public.accounts a
where not a.is_card
group by a.kind, a.currency;

-- Existing cards, recognised from the cash account type recorded in the
-- report of the sync that followed their consent.
update public.accounts a
set is_card = true
from public.bank_sync_runs r
cross join lateral jsonb_array_elements(r.report -> 'accounts') as entry
where r.connection_id = a.connection_id
  and entry -> 'details' ->> 'cash_account_type' = 'CARD'
  and entry ->> 'name' = a.name;
