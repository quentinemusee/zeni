-- Besides the booked balance, banks may give an expected one (ISO 20022
-- XPCD: booked plus the operations of the day and those not booked yet).
-- Both are kept and shown; the net worth totals both.

alter table public.accounts
  add column expected_balance_cents bigint;

comment on column public.accounts.expected_balance_cents is
  'Expected balance (XPCD) given by the bank, null when it gives none.';

drop function public.bank_set_account_balance(uuid, bigint, text, timestamptz, text);

create function public.bank_set_account_balance(
  p_account_id uuid,
  p_balance_cents bigint,
  p_balance_type text,
  p_balance_at timestamptz,
  p_currency text default null,
  p_expected_balance_cents bigint default null
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.accounts
  set balance_cents = p_balance_cents,
      balance_type = p_balance_type,
      balance_at = p_balance_at,
      expected_balance_cents = p_expected_balance_cents,
      currency = case
        when p_currency ~ '^[A-Z]{3}$' and p_currency <> 'XXX' then p_currency
        else currency
      end
  where id = p_account_id and connection_id is not null;
$$;

revoke execute on function
  public.bank_set_account_balance(uuid, bigint, text, timestamptz, text, bigint)
from public, anon, authenticated;

grant execute on function
  public.bank_set_account_balance(uuid, bigint, text, timestamptz, text, bigint)
to service_role;

-- Totals by kind and currency. expected_balance_cents sums the expected
-- balance of the accounts that have one and the balance of the others; it is
-- null when none of them has one.
create or replace view public.v_net_worth
with (security_invoker = true)
as
select
  a.kind,
  a.currency,
  sum(a.balance_cents)::bigint as balance_cents,
  count(*)::integer as account_count,
  case
    when bool_or(a.expected_balance_cents is not null)
      then sum(coalesce(a.expected_balance_cents, a.balance_cents))::bigint
  end as expected_balance_cents
from public.accounts a
where not a.is_card and a.currency is not null
group by a.kind, a.currency;
