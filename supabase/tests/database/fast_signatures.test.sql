-- Set-based signatures: same result as private.transaction_signature.
begin;

create extension if not exists pgtap with schema extensions;

select plan(5);

insert into auth.users (id, email, raw_user_meta_data)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values (
  '33333333-3333-3333-3333-333333333333',
  '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank', 'FR',
  now() + interval '180 days'
);

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
values (
  'a0000000-0000-0000-0000-000000000001',
  (select id from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main',
  'EUR', false
);

set local role service_role;

-- 60 merchants paid by card in 6 cities (bank word "CB", context cities),
-- plus a transfer with a counterparty, a too short label and an empty one.
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  (select jsonb_agg(x) from (
    select jsonb_build_object(
      'fingerprint', 'f' || i,
      'booked_at', '2026-12-01',
      'amount_cents', -100 - i,
      'currency', 'EUR',
      'raw_label', 'CB SHOP' || chr(65 + i / 26) || chr(65 + i % 26) || ' '
        || (array['PARIS', 'LYON', 'NICE', 'LILLE', 'NANTES', 'BREST'])[1 + i % 6],
      'status', 'booked'
    ) as x
    from generate_series(0, 59) as i
    union all
    select jsonb_build_object(
      'fingerprint', 'cp', 'booked_at', '2026-12-02', 'amount_cents', 5000,
      'currency', 'EUR', 'raw_label', 'VIR SEPA RECU', 'counterparty',
      'Employer', 'status', 'booked')
    union all
    select jsonb_build_object(
      'fingerprint', 'short', 'booked_at', '2026-12-02', 'amount_cents', -10,
      'currency', 'EUR', 'raw_label', 'CB AB', 'status', 'booked')
    union all
    select jsonb_build_object(
      'fingerprint', 'empty', 'booked_at', '2026-12-02', 'amount_cents', -20,
      'currency', 'EUR', 'raw_label', '', 'status', 'booked')
  ) s)
);

reset role;

select ok(
  exists (select 1 from private.label_noise where institution_name = 'Mock Bank'),
  'the fixture has noise words'
);

select ok(
  exists (select 1 from private.label_context where institution_name = 'Mock Bank'),
  'the fixture has context words'
);

select is(
  (select count(*)::integer
   from public.transactions t
   join private.bank_signatures('Mock Bank') x on x.transaction_id = t.id
   where x.signature is distinct from private.transaction_signature(
     'Mock Bank', t.normalized_label, t.counterparty)),
  0,
  'set-based signatures equal the row-by-row ones'
);

select is(
  (select count(*)::integer from private.bank_signatures('Mock Bank')),
  63,
  'every transaction of the bank gets a row'
);

select is(
  (select count(*)::integer
   from public.transactions t
   join private.bank_signatures('Mock Bank') x on x.transaction_id = t.id
   where t.signature is distinct from x.signature),
  0,
  'the ingest stores the set-based signatures'
);

select * from finish();
rollback;
