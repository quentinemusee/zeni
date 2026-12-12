-- Some banks (Boursorama) report their accounts in "XXX" (no currency) while
-- balances and transactions carry the real one. The balance RPC now also
-- corrects the account currency, and existing XXX accounts are repaired.

drop function public.bank_set_account_balance(uuid, bigint, text, timestamptz);

create function public.bank_set_account_balance(
  p_account_id uuid,
  p_balance_cents bigint,
  p_balance_type text,
  p_balance_at timestamptz,
  p_currency text default null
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
      currency = case
        when p_currency ~ '^[A-Z]{3}$' and p_currency <> 'XXX' then p_currency
        else currency
      end
  where id = p_account_id and connection_id is not null;
$$;

revoke execute on function
  public.bank_set_account_balance(uuid, bigint, text, timestamptz, text)
from public, anon, authenticated;

grant execute on function
  public.bank_set_account_balance(uuid, bigint, text, timestamptz, text)
to service_role;

update public.accounts a
set currency = coalesce(
  (
    select t.currency
    from public.transactions t
    where t.account_id = a.id
    group by t.currency
    order by count(*) desc
    limit 1
  ),
  'EUR'
)
where a.currency = 'XXX';
