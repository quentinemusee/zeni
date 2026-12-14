-- Faster signature refresh, one bank ingest at a time.
--
-- Every ingest refreshes the signatures of all the bank's transactions.
-- private.transaction_signature, called row by row, took over 7 s for a
-- bank of 5,000 transactions: syncs ran past the statement timeout, and two
-- accounts of the same bank refreshing together collided on label_noise.
-- The signatures are now computed in one set-based query (same result as
-- private.transaction_signature, checked by the tests), and the ingests of
-- a bank wait for each other.

-- The signatures of all the transactions of a bank, as
-- private.transaction_signature computes them one by one.
create function private.bank_signatures(p_institution text)
returns table (transaction_id uuid, signature text)
language sql
stable
security definer
set search_path = ''
as $$
  with tx as (
    select t.id, t.normalized_label, t.counterparty
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
  ),
  -- Words without the bank's noise, numbered again from 1.
  words as (
    select tx.id, w.token,
      row_number() over (partition by tx.id order by w.position) as position,
      exists (
        select 1 from private.label_context x
        where x.institution_name = p_institution and x.token = w.token
      ) as is_context
    from tx
    cross join lateral unnest(string_to_array(tx.normalized_label, ' '))
      with ordinality as w (token, position)
    where w.token <> ''
      and not exists (
        select 1 from private.label_noise n
        where n.institution_name = p_institution and n.token = w.token
      )
  ),
  -- The last word that is not context; the first word always stays.
  kept as (
    select w.id,
      greatest(coalesce(max(w.position) filter (where not w.is_context), 0), 1)
        as last_position
    from words w
    group by w.id
  ),
  cleaned as (
    select w.id, string_agg(w.token, ' ' order by w.position) as label
    from words w
    join kept k on k.id = w.id
    where w.position <= k.last_position
    group by w.id
  )
  select tx.id, case when length(s.signature) >= 3 then s.signature end
  from tx
  left join cleaned c on c.id = tx.id
  cross join lateral (
    select coalesce(nullif(public.normalize_label(tx.counterparty), ''), c.label)
      as signature
  ) s;
$$;

-- Same contract, set-based.
create or replace function private.refresh_signatures(p_institution text)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  changed text[];
begin
  perform private.refresh_label_noise(p_institution);
  perform private.refresh_label_context(p_institution);

  with changes as materialized (
    select t.id, t.signature as old_signature, x.signature as new_signature
    from private.bank_signatures(p_institution) x
    join public.transactions t on t.id = x.transaction_id
    where t.signature is distinct from x.signature
  ),
  updated as (
    update public.transactions t
    set signature = c.new_signature
    from changes c
    where t.id = c.id
  )
  select coalesce(array_agg(distinct s) filter (where s is not null), '{}')
  into changed
  from changes c
  cross join lateral (values (c.old_signature), (c.new_signature)) v (s);

  return changed;
end;
$$;

revoke execute on function private.bank_signatures(text)
from public, anon, authenticated;

-- Same as before, waiting for the other ingests of the same bank.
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
  -- One ingest at a time per bank: the refresh below rewrites the bank's
  -- word lists and the signatures of all its transactions, so two accounts
  -- of a bank ingested together would collide or deadlock. Taken before
  -- any write.
  perform pg_advisory_xact_lock(
    hashtext('bank_ingest_transactions'), hashtext(c.institution_name)
  )
  from public.accounts a
  join public.bank_connections c on c.id = a.connection_id
  where a.id = p_account_id;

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
