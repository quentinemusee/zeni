-- Remittance lines kept one by one.
--
-- Banks give the label of a transaction as several remittance lines, which
-- the sync joins into raw_label. Some lines name the merchant, others change
-- with every transaction (references, payment details): keeping the lines
-- apart lets the merchant signature be measured line by line later.

alter table public.transactions
  add column remittance_lines text[];

comment on column public.transactions.remittance_lines is
  'Non-empty remittance lines as the bank gave them, in order; null when '
  'they were not received (transactions imported before this column).';

-- Same as before, plus the remittance lines, which also fill in the lines
-- of transactions imported before.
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
    proprietary_code text,
    remittance_lines text[]
  );

  update public.transactions t
  set merchant_category_code = coalesce(
        t.merchant_category_code, i.merchant_category_code),
      bank_transaction_code = coalesce(
        t.bank_transaction_code, i.bank_transaction_code),
      proprietary_code = coalesce(t.proprietary_code, i.proprietary_code),
      remittance_lines = coalesce(t.remittance_lines, i.remittance_lines)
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
      or (t.remittance_lines is null and i.remittance_lines is not null)
    );

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status,
    merchant_category_code, bank_transaction_code, proprietary_code,
    remittance_lines
  )
  select p_account_id, i.provider_tx_id, i.fingerprint, i.booked_at,
    i.value_at, i.amount_cents, i.currency, coalesce(i.raw_label, ''),
    i.counterparty, i.status, i.merchant_category_code,
    i.bank_transaction_code, i.proprietary_code, i.remittance_lines
  from pg_temp.incoming i
  on conflict do nothing;

  get diagnostics inserted = row_count;
  drop table pg_temp.incoming;

  perform private.refresh_account_transactions(p_account_id);
  return inserted;
end;
$$;
