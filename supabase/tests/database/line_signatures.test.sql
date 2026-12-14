-- Merchant signatures without reference lines.
begin;

create extension if not exists pgtap with schema extensions;

select plan(8);

insert into auth.users (id, email, raw_user_meta_data)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}');

select set_config(
  'test.space',
  (select id::text from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  true
);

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
  'a0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
  '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main',
  'EUR', false
);

-- A direct debit whose second line is a reference: 6 of them first, too
-- few to measure the line.
create function pg_temp.debits(p_from integer, p_to integer)
returns jsonb
language sql
as $$
  select jsonb_agg(jsonb_build_object(
    'fingerprint', 'd' || i,
    'booked_at', '2026-12-01',
    'amount_cents', -4000 - i,
    'currency', 'EUR',
    'raw_label', 'PRLV EDF REF' || chr(65 + i / 26) || chr(65 + i % 26),
    'remittance_lines',
      jsonb_build_array('PRLV EDF', 'REF' || chr(65 + i / 26) || chr(65 + i % 26)),
    'status', 'booked'))
  from generate_series(p_from, p_to) as i;
$$;

select set_config('test.first', pg_temp.debits(0, 5)::text, true);
select set_config('test.second', pg_temp.debits(6, 11)::text, true);

set local role service_role;

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  current_setting('test.first')::jsonb
);

reset role;

select is(
  (select count(distinct signature)::integer from public.transactions
   where fingerprint like 'd%'),
  6,
  'below the minimum, a line is not measured and each debit keeps its own signature'
);

insert into public.provisions
  (space_id, name, amount_cents, currency, starts_on, signature)
select current_setting('test.space')::uuid, 'Power', 4000, 'EUR', '2026-12-01',
  signature
from public.transactions where fingerprint = 'd0';

set local role service_role;

-- 6 more debits, 2 whose first line has no word, and 3 card payments on 3
-- lines (too few to measure).
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  current_setting('test.second')::jsonb || $$[
    {"fingerprint": "n1", "booked_at": "2026-12-02", "amount_cents": -100,
     "currency": "EUR", "raw_label": "1234 REFZA", "status": "booked",
     "remittance_lines": ["1234", "REFZA"]},
    {"fingerprint": "n2", "booked_at": "2026-12-02", "amount_cents": -100,
     "currency": "EUR", "raw_label": "5678 REFZB", "status": "booked",
     "remittance_lines": ["5678", "REFZB"]},
    {"fingerprint": "c1", "booked_at": "2026-12-03", "amount_cents": -300,
     "currency": "EUR", "raw_label": "CB CAFE XA LYON", "status": "booked",
     "remittance_lines": ["CB CAFE", "XA", "LYON"]},
    {"fingerprint": "c2", "booked_at": "2026-12-03", "amount_cents": -300,
     "currency": "EUR", "raw_label": "CB CAFE XB LYON", "status": "booked",
     "remittance_lines": ["CB CAFE", "XB", "LYON"]},
    {"fingerprint": "c3", "booked_at": "2026-12-03", "amount_cents": -300,
     "currency": "EUR", "raw_label": "CB CAFE XC LYON", "status": "booked",
     "remittance_lines": ["CB CAFE", "XC", "LYON"]}
  ]$$::jsonb
);

reset role;

select results_eq(
  $$select line_count, position from private.label_reference_lines
    where institution_name = 'Mock Bank'$$,
  $$values (2, 2)$$,
  'the line that is unique in most transactions is a reference'
);

select results_eq(
  $$select distinct signature from public.transactions where fingerprint like 'd%'$$,
  $$values ('PRLV EDF'::text)$$,
  'the debits share the signature of their lines without the reference'
);

select is(
  (select signature from public.transactions where fingerprint = 'n1'),
  'REFZA',
  'when only bank words remain, the whole label gives the signature'
);

select is(
  (select count(distinct signature)::integer from public.transactions
   where fingerprint like 'c%'),
  3,
  'lines of a shape seen too rarely are all kept'
);

select is(
  (select signature from public.provisions where name = 'Power'),
  'PRLV EDF',
  'a provision follows its signature when it became another one'
);

select is(
  (select signature from public.transactions where fingerprint = 'n2'),
  private.transaction_signature('Mock Bank', public.normalize_label('5678 REFZB'), null),
  'the fallback is the signature of the whole label'
);

select ok(
  not has_function_privilege(
    'authenticated', 'private.refresh_label_reference_lines(text)', 'execute'),
  'members cannot measure the reference lines'
);

select * from finish();
rollback;
