-- Transaction versions (incremental refresh of the app's cache).
begin;

create extension if not exists pgtap with schema extensions;

select plan(8);

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('33333333-3333-3333-3333-333333333333',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
values
  ('a0000000-0000-0000-0000-000000000001',
   (select id from public.spaces
    where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Alice',
   'EUR', false);

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "v1", "booked_at": "2026-11-01", "amount_cents": -500,
     "currency": "EUR", "raw_label": "CARTE BAKERY", "status": "booked"},
    {"fingerprint": "v2", "booked_at": "2026-11-02", "amount_cents": -900,
     "currency": "EUR", "raw_label": "CARTE GROCER", "status": "booked"}]'
);
reset role;

create function pg_temp.version(p_fingerprint text)
returns bigint
language sql
security definer
as $$ select version from public.transactions where fingerprint = p_fingerprint $$;

select set_config('test.v1', pg_temp.version('v1')::text, true);
select set_config('test.v2', pg_temp.version('v2')::text, true);
select set_config(
  'test.tx1',
  (select id::text from public.transactions where fingerprint = 'v1'),
  true
);
select set_config(
  'test.groceries',
  (select c.id::text from public.categories c
   join public.spaces s on s.id = c.space_id
   where s.personal_owner_id = '11111111-1111-1111-1111-111111111111'
     and c.name_key = 'groceries'),
  true
);

-- ---------------------------------------------------------------------------
-- Visibility
-- ---------------------------------------------------------------------------

set local role anon;
select throws_ok(
  $$select public.transaction_versions()$$,
  '42501',
  null,
  'anon cannot list versions'
);
reset role;

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);
select is(
  public.transaction_versions()::text,
  '[]',
  'Bob sees no version of Alice''s transactions'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);
select is(
  (select count(*)::int from json_array_elements(public.transaction_versions())),
  2,
  'Alice sees the version of each of her transactions'
);
select is(
  (select (e->>1)::bigint from json_array_elements(public.transaction_versions()) e
   where e->>0 = current_setting('test.tx1')),
  (select version from public.v_transactions
   where id = current_setting('test.tx1')::uuid),
  'the listed version is the one of v_transactions'
);

-- ---------------------------------------------------------------------------
-- Changes
-- ---------------------------------------------------------------------------

select public.set_transaction_category(
  current_setting('test.tx1')::uuid,
  current_setting('test.groceries')::uuid
);
reset role;

select ok(
  pg_temp.version('v1') <> current_setting('test.v1')::bigint,
  'a new category gives the transaction a new version'
);
select is(
  pg_temp.version('v2'),
  current_setting('test.v2')::bigint,
  'other transactions keep their version'
);

select set_config('test.v2', pg_temp.version('v2')::text, true);
update public.transactions set raw_label = raw_label where fingerprint = 'v2';
select is(
  pg_temp.version('v2'),
  current_setting('test.v2')::bigint,
  'an update that changes nothing keeps the version'
);

update public.transactions set status = 'pending' where fingerprint = 'v2';
select ok(
  pg_temp.version('v2') <> current_setting('test.v2')::bigint,
  'a changed transaction gets a new version'
);

select * from finish();

rollback;
