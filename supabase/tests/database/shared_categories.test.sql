-- Signatures and shared default categories (milestone 3).
begin;

create extension if not exists pgtap with schema extensions;

select plan(17);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Carol bank at Mock Bank, Bob at Other Bank, whose
-- labels wrap the same merchants differently.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

create function pg_temp.space(p_user uuid)
returns uuid
language sql
as $$ select id from public.spaces where personal_owner_id = p_user $$;

create function pg_temp.cat(p_user uuid, p_key text)
returns uuid
language sql
as $$
  select id from public.categories
  where space_id = pg_temp.space(p_user) and name_key = p_key
$$;

create function pg_temp.tx(p_fingerprint text)
returns uuid
language sql
as $$ select id from public.transactions where fingerprint = p_fingerprint $$;

-- The category of a transaction with a single split.
create function pg_temp.tx_cat(p_fingerprint text)
returns uuid
language sql
as $$
  select s.category_id from public.transaction_splits s
  where s.transaction_id = pg_temp.tx(p_fingerprint)
$$;

-- 60 card payments to MERCHANTA, MERCHANTB, ... wrapped in a bank's words.
create function pg_temp.payments(p_prefix text, p_before text, p_after text)
returns jsonb
language sql
as $$
  select jsonb_agg(jsonb_build_object(
    'fingerprint', p_prefix || i,
    'booked_at', '2026-11-01',
    'amount_cents', -100 - i,
    'currency', 'EUR',
    'raw_label', p_before || ' 01/11 MERCHANT'
      || translate(i::text, '0123456789', 'ABCDEFGHIJ') || ' ' || p_after,
    'status', 'booked'
  ))
  from generate_series(0, 59) as i
$$;

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('33333333-3333-3333-3333-333333333333',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days'),
  ('55555555-5555-5555-5555-555555555555',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Other Bank',
   'FR', now() + interval '180 days'),
  ('66666666-6666-6666-6666-666666666666',
   '44444444-4444-4444-4444-444444444444', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
values
  ('a0000000-0000-0000-0000-000000000001',
   pg_temp.space('11111111-1111-1111-1111-111111111111'),
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Alice',
   'EUR', false),
  ('a0000000-0000-0000-0000-000000000002',
   pg_temp.space('22222222-2222-2222-2222-222222222222'),
   '55555555-5555-5555-5555-555555555555', 'ref-2', 'checking', 'Bob',
   'EUR', false),
  ('a0000000-0000-0000-0000-000000000003',
   pg_temp.space('44444444-4444-4444-4444-444444444444'),
   '66666666-6666-6666-6666-666666666666', 'ref-3', 'checking', 'Carol',
   'EUR', false);

-- ---------------------------------------------------------------------------
-- Signatures
-- ---------------------------------------------------------------------------

select set_config('test.payload', pg_temp.payments('a', 'CARTE', 'CB*4972')::text, true);
set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null, current_setting('test.payload')::jsonb
);
reset role;

select results_eq(
  $$select token from private.label_noise
    where institution_name = 'Mock Bank' order by token$$,
  array['CARTE', 'CB'],
  'the words in most of a bank''s labels are measured as the bank''s'
);

select is(
  (select signature from public.transactions where fingerprint = 'a1'),
  'MERCHANTB',
  'the signature leaves the bank''s words out'
);

select is(
  private.transaction_signature('Mock Bank', 'CARTE MERCHANTB CB', 'Le Shop'),
  'LE SHOP',
  'the counterparty, when the bank gives one, is the signature'
);

select is(
  private.transaction_signature('Mock Bank', 'CARTE AB CB', null),
  null,
  'a signature too short to name a merchant is left out'
);

-- ---------------------------------------------------------------------------
-- A correction in one space only stays there
-- ---------------------------------------------------------------------------

select set_config('test.v1', (pg_temp.tx('a1'))::text, true);
select set_config('test.v2', (pg_temp.cat('11111111-1111-1111-1111-111111111111', 'groceries'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
reset role;

select is(
  private.shared_category(
    pg_temp.space('22222222-2222-2222-2222-222222222222'), 'MERCHANTB'
  ),
  null,
  'a signature seen in one space is not shared'
);

-- ---------------------------------------------------------------------------
-- Bob, at another bank, gets the default
-- ---------------------------------------------------------------------------

select set_config('test.payload', pg_temp.payments('b', 'FACTURE CARTE DU', '')::text, true);
set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null, current_setting('test.payload')::jsonb
);
reset role;

select is(
  (select signature from public.transactions where fingerprint = 'b1'),
  'MERCHANTB',
  'another bank''s wording gives the same signature'
);

select is(
  pg_temp.tx_cat('b1'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'groceries'),
  'a new transaction takes the shared default'
);

select is(
  pg_temp.tx_cat('b2'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'uncategorized'),
  'a shared signature nobody corrected stays to sort'
);

select set_config('test.v1', (pg_temp.tx('a2'))::text, true);
select set_config('test.v2', (pg_temp.cat('11111111-1111-1111-1111-111111111111', 'sport'))::text, true);
select set_config('test.v3', (pg_temp.space('11111111-1111-1111-1111-111111111111'))::text, true);
select set_config('test.v4', (pg_temp.tx('a3'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
select public.create_category(
  current_setting('test.v3')::uuid, null, 'Mine',
  null, null
);
select public.set_transaction_category(
  current_setting('test.v4')::uuid,
  (select id from public.categories where name = 'Mine')
);
reset role;

select is(
  pg_temp.tx_cat('b2'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'sport'),
  'a correction sorts the other spaces'' transactions again'
);

select is(
  pg_temp.tx_cat('b3'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'uncategorized'),
  'a created category does not vote'
);

-- ---------------------------------------------------------------------------
-- Bob's correction is his own first; votes decide the default
-- ---------------------------------------------------------------------------

select set_config('test.v1', (pg_temp.tx('b1'))::text, true);
select set_config('test.v2', (pg_temp.cat('22222222-2222-2222-2222-222222222222', 'restaurants'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
reset role;

-- Bob voted first.
update public.transaction_splits
set created_at = now() - interval '1 day'
where transaction_id = pg_temp.tx('b1');

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000003', null,
  $$[{"fingerprint": "c1", "booked_at": "2026-11-02", "amount_cents": -999,
      "currency": "EUR", "raw_label": "CARTE 02/11 MERCHANTB CB*1111",
      "status": "booked"}]$$::jsonb
);
reset role;

select is(
  pg_temp.tx_cat('c1'),
  pg_temp.cat('44444444-4444-4444-4444-444444444444', 'restaurants'),
  'on a tie, the category voted first wins'
);

select set_config('test.v1', (pg_temp.tx('c1'))::text, true);
select set_config('test.v2', (pg_temp.cat('44444444-4444-4444-4444-444444444444', 'groceries'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
reset role;

select is(
  private.shared_category(
    pg_temp.space('22222222-2222-2222-2222-222222222222'), 'MERCHANTB'
  ),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'groceries'),
  'the most voted category becomes the default'
);

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null,
  $$[{"fingerprint": "b-new", "booked_at": "2026-11-03", "amount_cents": -777,
      "currency": "EUR", "raw_label": "FACTURE CARTE DU 031126 MERCHANTB",
      "status": "booked"}]$$::jsonb
);
reset role;

select is(
  pg_temp.tx_cat('b-new'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'restaurants'),
  'a space''s own correction comes before the shared default'
);

select is(
  pg_temp.tx_cat('b2'),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'sport'),
  'sync keeps the shared defaults'
);

-- ---------------------------------------------------------------------------
-- On a tie, the category that reached it first keeps the default
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values ('77777777-7777-7777-7777-777777777777', 'dave@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('88888888-8888-8888-8888-888888888888',
   '77777777-7777-7777-7777-777777777777', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
values
  ('a0000000-0000-0000-0000-000000000004',
   pg_temp.space('77777777-7777-7777-7777-777777777777'),
   '88888888-8888-8888-8888-888888888888', 'ref-4', 'checking', 'Dave',
   'EUR', false);

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000004', null,
  $$[{"fingerprint": "d1", "booked_at": "2026-11-04", "amount_cents": -555,
      "currency": "EUR", "raw_label": "CARTE 04/11 MERCHANTB CB*2222",
      "status": "booked"}]$$::jsonb
);
reset role;

select set_config('test.v1', (pg_temp.tx('d1'))::text, true);
select set_config('test.v2', (pg_temp.cat('77777777-7777-7777-7777-777777777777', 'groceries'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "77777777-7777-7777-7777-777777777777", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
reset role;

select set_config('test.v1', (pg_temp.tx('a1'))::text, true);
select set_config('test.v2', (pg_temp.cat('11111111-1111-1111-1111-111111111111', 'restaurants'))::text, true);
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);
select public.set_transaction_category(
  current_setting('test.v1')::uuid,
  current_setting('test.v2')::uuid
);
reset role;

-- Restaurants is voted first (Bob), groceries reaches two votes (Carol,
-- Dave), then restaurants catches up (Alice, changing her vote).
update public.transaction_splits s
set created_at = now() - v.age
from (values
  ('b1', interval '3 days'), ('c1', interval '2 days'),
  ('d1', interval '1 day'), ('a1', interval '0 days')
) as v (fingerprint, age)
where s.transaction_id = pg_temp.tx(v.fingerprint);

select is(
  private.shared_category(
    pg_temp.space('22222222-2222-2222-2222-222222222222'), 'MERCHANTB'
  ),
  pg_temp.cat('22222222-2222-2222-2222-222222222222', 'groceries'),
  'on a tie, the category that reached it first keeps the default'
);

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

select ok(
  not has_function_privilege(
    'authenticated', 'private.shared_category(uuid, text)', 'execute'
  )
  and not has_function_privilege(
    'authenticated', 'private.recategorize_signatures(text[])', 'execute'
  ),
  'clients cannot call the shared default functions'
);

select ok(
  (select c.relrowsecurity from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'private' and c.relname = 'label_noise'),
  'RLS is enabled on the bank words'
);

select * from finish();

rollback;
