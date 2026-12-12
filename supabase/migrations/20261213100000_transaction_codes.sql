-- Milestone 3 groundwork: the standard codes a bank may attach to a
-- transaction, for a categorization that needs no list of merchant names:
-- * merchant_category_code: ISO 18245 code of a card payment;
-- * bank_transaction_code: ISO 20022 domain/family/subfamily;
-- * proprietary_code: the bank's own code.
-- The sync report counts them per account, to check what each bank gives.

alter table public.transactions
  add column merchant_category_code text
    check (merchant_category_code ~ '^[0-9]{4}$'),
  add column bank_transaction_code text
    check (length(bank_transaction_code) <= 100),
  add column proprietary_code text
    check (length(proprietary_code) <= 100);

-- Same contract as before; also stores the codes, and fills them on rows
-- already stored without them (found by bank id, else by fingerprint).
create or replace function public.bank_ingest_transactions(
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

  create temporary table incoming on commit drop as
  select x.*
  from jsonb_to_recordset(p_transactions) as x (
    provider_tx_id text,
    fingerprint text,
    booked_at date,
    value_at date,
    amount_cents bigint,
    currency text,
    raw_label text,
    counterparty text,
    status public.transaction_status,
    merchant_category_code text,
    bank_transaction_code text,
    proprietary_code text
  );

  update public.transactions t
  set merchant_category_code = coalesce(
        t.merchant_category_code, i.merchant_category_code),
      bank_transaction_code = coalesce(
        t.bank_transaction_code, i.bank_transaction_code),
      proprietary_code = coalesce(t.proprietary_code, i.proprietary_code)
  from pg_temp.incoming i
  where t.account_id = p_account_id
    and (
      (i.provider_tx_id is not null and t.provider_tx_id = i.provider_tx_id)
      or t.fingerprint = i.fingerprint
    )
    and (
      (t.merchant_category_code is null and i.merchant_category_code is not null)
      or (t.bank_transaction_code is null and i.bank_transaction_code is not null)
      or (t.proprietary_code is null and i.proprietary_code is not null)
    );

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status,
    merchant_category_code, bank_transaction_code, proprietary_code
  )
  select p_account_id, i.provider_tx_id, i.fingerprint, i.booked_at,
    i.value_at, i.amount_cents, i.currency, coalesce(i.raw_label, ''),
    i.counterparty, i.status, i.merchant_category_code,
    i.bank_transaction_code, i.proprietary_code
  from pg_temp.incoming i
  on conflict do nothing;

  get diagnostics inserted = row_count;
  drop table pg_temp.incoming;
  return inserted;
end;
$$;
