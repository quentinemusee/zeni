-- Provisions, recurring series and the balance header (milestone 5).
begin;

create extension if not exists pgtap with schema extensions;

select plan(33);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice has a current account, Bob a space of his own.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}');

select set_config(
  'test.space',
  (select id::text from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  true
);
select set_config(
  'test.bob_space',
  (select id::text from public.spaces
   where personal_owner_id = '22222222-2222-2222-2222-222222222222'),
  true
);
select set_config(
  'test.insurance',
  (select id::text from public.categories
   where space_id = current_setting('test.space')::uuid
     and name_key = 'home_insurance'),
  true
);
select set_config(
  'test.taxes',
  (select id::text from public.categories
   where space_id = current_setting('test.space')::uuid
     and name_key = 'taxes'),
  true
);
select set_config(
  'test.m', date_trunc('month', current_date::timestamp)::date::text, true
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
   currency, balance_cents)
values (
  'a0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
  '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main', 'EUR',
  500000
);

create function pg_temp.tx(p_fingerprint text)
returns uuid
language sql
as $$ select id from public.transactions where fingerprint = p_fingerprint $$;

-- Stores the rows to ingest, completed with their currency and status.
create function pg_temp.payload(p_rows jsonb)
returns text
language sql
as $$
  select set_config('test.payload',
    (select jsonb_agg(r || '{"currency": "EUR", "status": "booked"}'::jsonb)
     from jsonb_array_elements(p_rows) r)::text,
    true)
$$;

-- ---------------------------------------------------------------------------
-- Alice creates two provisions
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select set_config('test.home', public.create_provision(
  current_setting('test.space')::uuid, 'Home insurance', 120000,
  current_setting('test.insurance')::uuid, array['2026-12-15']::date[]
)::text, true);

select set_config('test.tax', public.create_provision(
  current_setting('test.space')::uuid, 'Property tax', 30000,
  current_setting('test.taxes')::uuid, array['2026-12-20']::date[]
)::text, true);

select throws_ok(
  $$select public.create_provision(
    current_setting('test.space')::uuid, 'Twice', 1000, null,
    array['2026-03-01', '2026-03-20']::date[])$$,
  '22023', null,
  'a provision has one due date per month'
);

reset role;

-- The home insurance started in January, the tax in October.
update public.provisions set starts_on = '2026-01-01'
where id = current_setting('test.home')::uuid;
update public.provisions set starts_on = '2026-10-01'
where id = current_setting('test.tax')::uuid;

set local role authenticated;

select is(
  (select share_cents from public.provision_progress(
     current_setting('test.space')::uuid, '2026-03-01')
   where provision_id = current_setting('test.home')::uuid),
  10000::bigint,
  'a yearly provision sets aside a twelfth each month'
);

select is(
  (select share_cents from public.provision_progress(
     current_setting('test.space')::uuid, '2026-10-01')
   where provision_id = current_setting('test.tax')::uuid),
  10000::bigint,
  'a provision created late spreads the amount over the months left'
);

select results_eq(
  $$select reserved_cents, next_due_on, next_months_left
    from public.provision_progress(
      current_setting('test.space')::uuid, '2026-11-01')
    where provision_id = current_setting('test.home')::uuid$$,
  $$values (110000::bigint, '2026-12-15'::date, 2)$$,
  'eleven months are reserved before the due date'
);

select is(
  (select sum(share_cents)::bigint from public.provision_shares(
     current_setting('test.space')::uuid, '2027-01-01')
   where provision_id = current_setting('test.home')::uuid),
  10000::bigint,
  'the next cycle starts after the due date'
);

-- ---------------------------------------------------------------------------
-- The due date goes by
-- ---------------------------------------------------------------------------

reset role;
select pg_temp.payload($$[
  {"fingerprint": "home", "booked_at": "2026-12-10", "amount_cents": -125000,
   "raw_label": "PRLV ASSURANCE MAISON 2027"},
  {"fingerprint": "bread", "booked_at": "2026-12-11", "amount_cents": -3000,
   "raw_label": "BOULANGERIE"},
  {"fingerprint": "far", "booked_at": "2026-12-12", "amount_cents": -200000,
   "raw_label": "GARAGE TRAVAUX"},
  {"fingerprint": "tax", "booked_at": "2026-11-05", "amount_cents": -30000,
   "raw_label": "IMPOTS FONCIERS"},
  {"fingerprint": "gift", "booked_at": "2026-11-28", "amount_cents": -20000,
   "raw_label": "MAGASIN DE JOUETS"}
]$$::jsonb);
set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  current_setting('test.payload')::jsonb
);
reset role;
select set_config('test.tx_home', pg_temp.tx('home')::text, true);
select set_config('test.tx_tax', pg_temp.tx('tax')::text, true);
select set_config('test.tx_bread', pg_temp.tx('bread')::text, true);
select set_config('test.tx_gift', pg_temp.tx('gift')::text, true);

-- The home insurance follows the signature of its payments.
update public.provisions
set signature = (select signature from public.transactions
                 where fingerprint = 'home')
where id = current_setting('test.home')::uuid;
select private.match_provisions(current_setting('test.space')::uuid);

set local role authenticated;

select is(
  (select m.transaction_id from public.provision_matches m
   where m.provision_id = current_setting('test.home')::uuid
     and m.kind = 'auto'),
  current_setting('test.tx_home')::uuid,
  'the transaction with the provision''s signature is linked'
);

select is(
  (select spent_cents from public.month_summary(
     current_setting('test.space')::uuid, '2026-12-01')),
  (10000 + 10000 + 3000 + 200000)::bigint,
  'the linked transaction gives way to the shares: nothing counts twice'
);

select results_eq(
  $$select reserved_cents, last_due_on, last_paid_cents, last_shortfall_cents
    from public.provision_progress(
      current_setting('test.space')::uuid, '2026-12-01')
    where provision_id = current_setting('test.home')::uuid$$,
  $$values (0::bigint, '2026-12-15'::date, 125000::bigint, 0::bigint)$$,
  'once paid, the reserve is spent and the real amount shows'
);

select is(
  (select reserved_cents from public.provision_progress(
     current_setting('test.space')::uuid, '2026-11-01')
   where provision_id = current_setting('test.home')::uuid),
  110000::bigint,
  'the months before the payment keep their reserve'
);

-- A budget of the provision's category counts its share.
reset role;
insert into public.budgets (id, space_id, category_id, currency)
values (
  'c0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
  current_setting('test.insurance')::uuid, 'EUR'
);
insert into public.budget_versions (budget_id, valid_from, amount_cents)
values ('c0000000-0000-0000-0000-000000000001', '2026-12-01', 20000);
set local role authenticated;

select is(
  (select spent_cents from public.budget_progress(
     current_setting('test.space')::uuid, '2026-12-01')),
  10000::bigint,
  'a category budget counts the share instead of the payment'
);

-- The tax is paid by hand a month early.
select lives_ok(
  $$select public.link_provision(current_setting('test.tx_tax')::uuid,
    current_setting('test.tax')::uuid)$$,
  'a transaction can be linked by hand'
);

select results_eq(
  $$select last_due_on, last_paid_cents, last_shortfall_cents
    from public.provision_progress(
      current_setting('test.space')::uuid, '2026-11-01')
    where provision_id = current_setting('test.tax')::uuid$$,
  $$values ('2026-12-20'::date, 30000::bigint, 10000::bigint)$$,
  'paying before the reserve is full shows what was missing'
);

-- Unlinking keeps the transaction from being linked again.
select lives_ok(
  $$select public.unlink_provision(current_setting('test.tx_home')::uuid)$$,
  'a link can be undone'
);

select results_eq(
  $$select m.transaction_id, m.kind::text from public.provision_matches m
    where m.provision_id = current_setting('test.home')::uuid
    order by m.kind$$,
  $$values (current_setting('test.tx_home')::uuid, 'rejected')$$,
  'an unlinked transaction is not linked again, and nothing else fits'
);

-- ---------------------------------------------------------------------------
-- A provision made from a past transaction
-- ---------------------------------------------------------------------------

select set_config('test.gifts', public.create_provision(
  current_setting('test.space')::uuid, 'Gifts', 20000, null,
  array['2026-11-28']::date[], current_setting('test.tx_gift')::uuid
)::text, true);

select results_eq(
  $$select p.signature = t.signature, p.starts_on
    from public.provisions p, public.transactions t
    where p.id = current_setting('test.gifts')::uuid
      and t.id = current_setting('test.tx_gift')::uuid$$,
  $$values (true, '2026-11-01'::date)$$,
  'it follows the transaction''s signature from the transaction''s month'
);

select results_eq(
  $$select last_transaction_id, last_paid_cents, last_shortfall_cents
    from public.provision_progress(
      current_setting('test.space')::uuid, '2026-11-01')
    where provision_id = current_setting('test.gifts')::uuid$$,
  $$values (current_setting('test.tx_gift')::uuid, 20000::bigint, 0::bigint)$$,
  'the transaction pays the occurrence it falls on'
);

-- ---------------------------------------------------------------------------
-- Recurring series and the balance header
-- ---------------------------------------------------------------------------

reset role;
select pg_temp.payload(jsonb_build_array(
  jsonb_build_object('fingerprint', 'tv3',
    'booked_at', (current_setting('test.m')::date - interval '3 months' + interval '4 days')::date,
    'amount_cents', -1599, 'raw_label', 'STREAMINGCO'),
  jsonb_build_object('fingerprint', 'tv2',
    'booked_at', (current_setting('test.m')::date - interval '2 months' + interval '4 days')::date,
    'amount_cents', -1599, 'raw_label', 'STREAMINGCO'),
  jsonb_build_object('fingerprint', 'tv1',
    'booked_at', (current_setting('test.m')::date - interval '1 month' + interval '4 days')::date,
    'amount_cents', -1599, 'raw_label', 'STREAMINGCO'),
  jsonb_build_object('fingerprint', 'gym1',
    'booked_at', (current_setting('test.m')::date - interval '1 month' + interval '6 days')::date,
    'amount_cents', -3000, 'raw_label', 'GYMCLUB'),
  jsonb_build_object('fingerprint', 'gym2',
    'booked_at', (current_setting('test.m')::date - interval '1 month' + interval '8 days')::date,
    'amount_cents', -3000, 'raw_label', 'GYMCLUB'),
  -- Three meals, one a month, but a week apart then five.
  jsonb_build_object('fingerprint', 'meal3',
    'booked_at', (current_setting('test.m')::date - interval '3 months' + interval '25 days')::date,
    'amount_cents', -2000, 'raw_label', 'MEALSHOME'),
  jsonb_build_object('fingerprint', 'meal2',
    'booked_at', (current_setting('test.m')::date - interval '2 months' + interval '2 days')::date,
    'amount_cents', -2000, 'raw_label', 'MEALSHOME'),
  jsonb_build_object('fingerprint', 'meal1',
    'booked_at', (current_setting('test.m')::date - interval '1 month' + interval '10 days')::date,
    'amount_cents', -2000, 'raw_label', 'MEALSHOME'),
  -- The same day each month, but an amount that doubles.
  jsonb_build_object('fingerprint', 'shop3',
    'booked_at', (current_setting('test.m')::date - interval '3 months' + interval '9 days')::date,
    'amount_cents', -1000, 'raw_label', 'CORNERSHOP'),
  jsonb_build_object('fingerprint', 'shop2',
    'booked_at', (current_setting('test.m')::date - interval '2 months' + interval '9 days')::date,
    'amount_cents', -1000, 'raw_label', 'CORNERSHOP'),
  jsonb_build_object('fingerprint', 'shop1',
    'booked_at', (current_setting('test.m')::date - interval '1 month' + interval '9 days')::date,
    'amount_cents', -2500, 'raw_label', 'CORNERSHOP')
));
set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  current_setting('test.payload')::jsonb
);
reset role;

set local role authenticated;

select results_eq(
  $$select signature, amount_cents, expected,
      next_due_on = (current_setting('test.m')::date + 4)
    from public.recurring_series(current_setting('test.space')::uuid)
    where signature in ('STREAMINGCO', 'GYMCLUB')$$,
  $$values ('STREAMINGCO', -1599::bigint, true, true)$$,
  'one transaction in each of the last three months makes a series'
);

select is(
  (select planned_out_cents from public.balance_header(
     current_setting('test.space')::uuid)),
  1599::bigint,
  'the expected recurring debits are planned'
);

select ok(
  (select available_cents = balance_cents - reserved_cents - planned_out_cents
     and month_end_cents = balance_cents - planned_out_cents + planned_in_cents
     and balance_cents = 500000
   from public.balance_header(current_setting('test.space')::uuid)),
  'available and month end follow from the balance, reserve and plans'
);

select is_empty(
  $$select 1 from public.recurring_series(current_setting('test.space')::uuid)
    where signature in ('MEALSHOME', 'CORNERSHOP')$$,
  'neither an uneven rhythm nor an uneven amount makes a series'
);

select public.ignore_recurring_series(
  current_setting('test.space')::uuid, 'STREAMINGCO', -1599, 'EUR');
select public.ignore_recurring_series(
  current_setting('test.space')::uuid, 'STREAMINGCO', -1, 'EUR');

select is_empty(
  $$select 1 from public.recurring_series(current_setting('test.space')::uuid)
    where signature = 'STREAMINGCO'$$,
  'a series that a member dismissed is no longer expected'
);

select is(
  (select planned_out_cents from public.balance_header(
     current_setting('test.space')::uuid)),
  0::bigint,
  'nor planned'
);

select public.restore_recurring_series(
  current_setting('test.space')::uuid, 'STREAMINGCO', -1599, 'EUR');

select results_eq(
  $$select expected from public.recurring_series(
      current_setting('test.space')::uuid)
    where signature = 'STREAMINGCO'$$,
  $$values (true)$$,
  'and is expected again once put back'
);

select throws_ok(
  $$insert into public.ignored_series (space_id, signature, direction, currency)
    values (current_setting('test.space')::uuid, 'GYMCLUB', -1, 'EUR')$$,
  '42501', null,
  'nobody writes the dismissed series directly'
);

select public.ignore_recurring_series(
  current_setting('test.space')::uuid, 'GYMCLUB', -3000, 'EUR');

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select is(
  (select count(*) from public.provisions)
    + (select count(*) from public.provision_matches)
    + (select count(*) from public.provision_due_dates),
  0::bigint,
  'another space''s provisions are invisible'
);

select is(
  (select count(*) from public.ignored_series),
  0::bigint,
  'another space''s dismissed series are invisible'
);

select throws_ok(
  $$select public.ignore_recurring_series(
    current_setting('test.space')::uuid, 'STREAMINGCO', -1599, 'EUR')$$,
  '42501', null,
  'a stranger dismisses nothing'
);

select is(
  (select count(*) from public.provision_progress(
     current_setting('test.space')::uuid, '2026-12-01')),
  0::bigint,
  'another space''s progress is empty'
);

select throws_ok(
  $$select public.create_provision(
    current_setting('test.space')::uuid, 'Intruder', 1000, null,
    array['2026-03-01']::date[])$$,
  '42501', null,
  'a non-member cannot create a provision'
);

select throws_ok(
  $$select public.link_provision(current_setting('test.tx_bread')::uuid,
    current_setting('test.home')::uuid)$$,
  '42501', null,
  'a non-member cannot link a transaction'
);

select throws_ok(
  $$select public.delete_provision(current_setting('test.home')::uuid)$$,
  '42501', null,
  'a non-member cannot delete a provision'
);

reset role;
set local role anon;

select throws_ok(
  'select count(*) from public.provisions',
  '42501', null,
  'anon cannot read provisions'
);

reset role;

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relname in ('provisions', 'provision_due_dates',
       'provision_matches')),
  'RLS is enabled on the provision tables'
);

select * from finish();

rollback;
