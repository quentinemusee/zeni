-- The operations that a bank gives in a file: what is already there, the
-- balance, undoing, and the bank that answers again (V1.1).
begin;

create extension if not exists pgtap with schema extensions;

select plan(48);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; Carol is nobody to them. Alice has an
-- account kept by hand, one linked to a bank, and its card.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member');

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
   currency, balance_cents, expected_balance_cents, balance_at, is_card)
select x.id::uuid,
  case x.space when 'Home' then '50000000-0000-0000-0000-000000000001'::uuid
    else (select s.id from public.spaces s
          where s.personal_owner_id = '11111111-1111-1111-1111-111111111111')
  end,
  case when x.ref is not null
    then '33333333-3333-3333-3333-333333333333'::uuid end,
  x.ref, 'checking', x.name, 'EUR', x.balance, x.expected,
  now() - interval '10 days', x.is_card
from (values
  ('a0000000-0000-0000-0000-000000000001', 'Me', null, 'By hand', 100000, null, false),
  ('a0000000-0000-0000-0000-000000000002', 'Me', 'ref-1', 'Linked', 50000, 48000, false),
  ('a0000000-0000-0000-0000-000000000003', 'Me', 'ref-2', 'Card', 0, null, true),
  ('a0000000-0000-0000-0000-000000000004', 'Home', null, 'Joint', 0, null, false)
) as x (id, space, ref, name, balance, expected, is_card);

-- A line of a file, some days ago.
create function pg_temp.line(
  n integer, days_ago integer, cents bigint, label text, choice text default 'new'
)
returns jsonb
language sql
as $$
  select jsonb_build_object('line', n, 'booked_at', current_date - days_ago,
    'amount_cents', cents, 'raw_label', label, 'choice', choice);
$$;

create function pg_temp.file(variadic lines jsonb[])
returns jsonb
language sql
as $$ select jsonb_agg(l) from unnest(lines) l; $$;

-- The lines of a file that the account already has.
create function pg_temp.known(account text, variadic lines jsonb[])
returns integer[]
language sql
as $$
  select coalesce(array_agg((k ->> 'line')::integer order by (k ->> 'line')::integer), '{}')
  from json_array_elements(
    public.preview_import(account::uuid, pg_temp.file(variadic lines)) -> 'known') k;
$$;

create function pg_temp.balance(account text)
returns bigint
language sql
as $$ select balance_cents from public.accounts where id = account::uuid $$;

create function pg_temp.labels(account text)
returns text[]
language sql
as $$
  select array_agg(raw_label order by booked_at, raw_label)
  from public.transactions where account_id = account::uuid
$$;

select set_config('test.hand', 'a0000000-0000-0000-0000-000000000001', true);
select set_config('test.linked', 'a0000000-0000-0000-0000-000000000002', true);
select set_config('test.card', 'a0000000-0000-0000-0000-000000000003', true);
select set_config('test.joint', 'a0000000-0000-0000-0000-000000000004', true);

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

select ok(
  not has_function_privilege('anon', 'public.preview_import(uuid, jsonb)', 'execute')
  and not has_function_privilege('anon',
    'public.import_lines(uuid, uuid, jsonb, bigint)', 'execute')
  and not has_function_privilege('anon', 'public.undo_import(uuid)', 'execute'),
  'nobody imports without signing in'
);

select ok(
  not has_table_privilege('anon', 'public.account_imports', 'select')
  and not has_table_privilege('authenticated', 'public.account_imports',
    'insert, update, delete'),
  'the imports are only written by their functions'
);

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}', true);

select throws_ok(
  $$ select public.preview_import(current_setting('test.hand')::uuid,
       pg_temp.file(pg_temp.line(1, 1, -100, 'X'))) $$,
  '42501', 'account not found',
  'nobody looks for operations in the account of another'
);

select throws_ok(
  $$ select public.import_lines(gen_random_uuid(),
       current_setting('test.joint')::uuid,
       pg_temp.file(pg_temp.line(1, 1, -100, 'X'))) $$,
  '42501', 'account not found',
  'nor imports into it'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}', true);

select throws_ok(
  $$ select public.preview_import(current_setting('test.card')::uuid,
       pg_temp.file(pg_temp.line(1, 1, -100, 'X'))) $$,
  '22023', 'a card has no operations of its own',
  'a card has no operations of its own'
);

-- ---------------------------------------------------------------------------
-- What a line must be
-- ---------------------------------------------------------------------------

select throws_ok(
  format($$ select public.preview_import(current_setting('test.hand')::uuid, %L) $$, x.lines),
  '22023', x.message, x.what
)
from (values
  ('null'::jsonb, 'between 1 and 10,000 lines', 'a file is a list'),
  ('[]', 'between 1 and 10,000 lines', 'that is not empty'),
  ((select jsonb_agg(pg_temp.line(i, 1, -100, 'X')) from generate_series(1, 10001) i),
   'between 1 and 10,000 lines', 'nor endless'),
  (pg_temp.file(pg_temp.line(1, 1, 0, 'X')), 'invalid line', 'a line has an amount'),
  (pg_temp.file(pg_temp.line(1, null, -100, 'X')), 'invalid line', 'a day'),
  (pg_temp.file(pg_temp.line(1, -400, -100, 'X')), 'invalid line', 'that is not far away'),
  (pg_temp.file(pg_temp.line(1, 1, -100, null)), 'invalid line', 'and a label')
) as x (lines, message, what);

-- ---------------------------------------------------------------------------
-- A first file, in an account kept by hand: its balance dates from 10 days ago
-- ---------------------------------------------------------------------------

select is(
  public.preview_import(current_setting('test.hand')::uuid,
    pg_temp.file(pg_temp.line(1, 12, -2000, 'CB MARKET')))::jsonb,
  jsonb_build_object('known', '[]'::jsonb, 'balance_cents', 100000,
    'counted_until', current_date - 10),
  'the preview tells the balance and the day it was right'
);

select is(
  public.import_lines('10000000-0000-0000-0000-000000000001',
    current_setting('test.hand')::uuid,
    pg_temp.file(
      pg_temp.line(1, 12, -2000, ' CB MARKET 12/03 '),
      pg_temp.line(2, 10, -1000, 'CB BAKERY'),
      pg_temp.line(3, 8, -500, 'CB COFFEE'),
      pg_temp.line(4, 5, 3000, 'VIR JOHN'),
      pg_temp.line(5, 5, -700, 'NOT THIS ONE', 'skip'))),
  4,
  'an import adds the lines that were chosen'
);

select is(
  pg_temp.labels(current_setting('test.hand')),
  array['CB MARKET 12/03', 'CB BAKERY', 'CB COFFEE', 'VIR JOHN'],
  'with their labels'
);

select is(
  (select array_agg(distinct (t.status::text, t.signature is not null,
     s.source::text, c.system_kind::text)::text)
   from public.transactions t
   join public.transaction_splits s on s.transaction_id = t.id
   join public.categories c on c.id = s.category_id
   where t.account_id = current_setting('test.hand')::uuid),
  array['(booked,t,auto,uncategorized)'],
  'booked, recognizable and waiting for a category'
);

select is(pg_temp.balance(current_setting('test.hand')), 102500::bigint,
  'the balance moves by what came after it was known');

select is(
  (select (first_on, last_on, added_count, counted_until, imported_by)::text
   from public.account_imports),
  (current_date - 12, current_date - 5, 4, current_date - 10,
   '11111111-1111-1111-1111-111111111111'::uuid)::text,
  'the import remembers what it did'
);

select is(
  public.import_lines('10000000-0000-0000-0000-000000000001',
    current_setting('test.hand')::uuid,
    pg_temp.file(pg_temp.line(1, 12, -2000, 'CB MARKET'))),
  4,
  'asked again after an answer that got lost, it answers the same'
);

select is(
  (select count(*)::integer from public.transactions
   where account_id = current_setting('test.hand')::uuid),
  4,
  'and adds nothing'
);

-- ---------------------------------------------------------------------------
-- The next file overlaps the first one
-- ---------------------------------------------------------------------------

select is(
  public.import_lines('10000000-0000-0000-0000-000000000002',
    current_setting('test.hand')::uuid,
    pg_temp.file(
      pg_temp.line(1, 8, -500, 'CB COFFEE'), pg_temp.line(2, 5, 3000, 'VIR JOHN'))),
  0,
  'a file that brings nothing new changes nothing'
);

select is(
  public.import_lines('10000000-0000-0000-0000-000000000003',
    current_setting('test.hand')::uuid,
    pg_temp.file(
      pg_temp.line(1, 8, -500, 'CB COFFEE'), pg_temp.line(2, 8, -500, 'CB COFFEE'),
      pg_temp.line(3, 5, 3000, 'VIR JOHN'), pg_temp.line(4, 0, -400, 'CB LUNCH'))),
  2,
  'the second of two alike and the new one are added'
);

select is(pg_temp.balance(current_setting('test.hand')), 101600::bigint,
  'an older day the balance did not count yet moves it too');

select throws_ok(
  $$ select public.undo_import('10000000-0000-0000-0000-000000000001') $$,
  '22023', 'only the last import can be undone',
  'the first import stays while the next one does'
);

select lives_ok(
  $$ select public.undo_import('10000000-0000-0000-0000-000000000003') $$,
  'the last one can be undone'
);

select is(
  pg_temp.labels(current_setting('test.hand')),
  array['CB MARKET 12/03', 'CB BAKERY', 'CB COFFEE', 'VIR JOHN'],
  'its operations are gone'
);

select is(pg_temp.balance(current_setting('test.hand')), 102500::bigint,
  'and the balance is back');

-- The balance that the file or the user gives counts all of its lines.
select public.import_lines('10000000-0000-0000-0000-000000000004',
  current_setting('test.hand')::uuid,
  pg_temp.file(pg_temp.line(1, 3, -400, 'CB LUNCH')), 99999);
select is(pg_temp.balance(current_setting('test.hand')), 99999::bigint,
  'a balance that is given is the balance');
select public.import_lines('10000000-0000-0000-0000-000000000005',
  current_setting('test.hand')::uuid,
  pg_temp.file(
    pg_temp.line(1, 4, -100, 'CB TEA'), pg_temp.line(2, 2, -200, 'CB SOUP')));
select is(pg_temp.balance(current_setting('test.hand')), 99799::bigint,
  'and what a later file brings counts after it');

-- As the user typing another balance, a moment later.
reset role;
update public.accounts set balance_cents = 1, balance_at = now() + interval '1 minute'
where id = current_setting('test.hand')::uuid;
set local role authenticated;
select public.undo_import('10000000-0000-0000-0000-000000000005');
select is(pg_temp.balance(current_setting('test.hand')), 1::bigint,
  'a balance typed since stays');

-- ---------------------------------------------------------------------------
-- Which lines are already there
-- ---------------------------------------------------------------------------

select public.import_lines('10000000-0000-0000-0000-000000000006',
  current_setting('test.joint')::uuid,
  pg_temp.file(
    pg_temp.line(1, 60, -2000, 'CB GROCER'), pg_temp.line(2, 59, -2000, 'CB BUTCHER'),
    pg_temp.line(3, 50, -5000, 'CASH MACHINE'),
    pg_temp.line(4, 40, -1500, 'CB CINEMA'),
    pg_temp.line(5, 30, -900, 'CB PARKING')));

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 61, -2000, 'GROCER'), pg_temp.line(2, 60, -2000, 'BUTCHER'),
    pg_temp.line(3, 20, 100, 'END')),
  array[1, 2],
  'another file may date everything one day earlier'
);

select is(
  (select array_agg(t.raw_label order by (k ->> 'line')::integer)
   from json_array_elements(public.preview_import(
     current_setting('test.joint')::uuid,
     pg_temp.file(
       pg_temp.line(1, 60, -2000, 'BUTCHER'), pg_temp.line(2, 58, -2000, 'GROCER'))
     ) -> 'known') k
   join public.transactions t on t.id = (k ->> 'transaction_id')::uuid),
  array['CB BUTCHER', 'CB GROCER'],
  'the labels tell which is which'
);

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 52, -5000, 'CHEQUE'), pg_temp.line(2, 50, -5000, 'RETRAIT'),
    pg_temp.line(3, 45, 100, 'END')),
  array[2],
  'with other words, the closest day wins'
);

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 45, -1500, 'CB CINEMA'), pg_temp.line(2, 35, -900, 'CB PARKING')),
  '{}'::integer[],
  'more than four days apart are two operations'
);

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 38, -1500, 'CB THEATER'), pg_temp.line(2, 34, 100, 'END')),
  '{}'::integer[],
  'a file says nothing of the days before it'
);

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 38, -1500, 'PAIEMENT CINEMA'), pg_temp.line(2, 34, 100, 'END')),
  '{}'::integer[],
  'even when a word is the same'
);

select is(
  pg_temp.known(current_setting('test.joint'),
    pg_temp.line(1, 38, -1500, 'CB CINEMA 14/12'), pg_temp.line(2, 34, 100, 'END')),
  array[1],
  'unless its label is'
);

select is(
  public.import_lines('10000000-0000-0000-0000-000000000007',
    current_setting('test.joint')::uuid,
    pg_temp.file(
      pg_temp.line(1, 40, -1500, 'CB CINEMA', 'add'),
      pg_temp.line(2, 30, -900, 'CB PARKING', 'new'))),
  1,
  'a line that is there is added when the user insists'
);

-- ---------------------------------------------------------------------------
-- Together
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}', true);

select is(
  (select array_agg(distinct account_id::text) from public.account_imports),
  array[current_setting('test.joint')],
  'the others only see the imports of what they share'
);

select lives_ok(
  $$ select public.undo_import('10000000-0000-0000-0000-000000000007') $$,
  'and may undo them'
);

select throws_ok(
  $$ select public.undo_import('10000000-0000-0000-0000-000000000004') $$,
  '42501', 'account not found',
  'but not those of an account of mine'
);

-- ---------------------------------------------------------------------------
-- An account linked to a bank
-- ---------------------------------------------------------------------------

reset role;
set local role service_role;
select public.bank_ingest_transactions(current_setting('test.linked')::uuid, null,
  jsonb_build_array(jsonb_build_object('provider_tx_id', 'b1', 'fingerprint', 'f1',
    'booked_at', current_date - 20, 'amount_cents', -4200, 'currency', 'EUR',
    'raw_label', 'CB GARAGE', 'status', 'booked')));
reset role;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}', true);

select is(
  public.import_lines('10000000-0000-0000-0000-000000000008',
    current_setting('test.linked')::uuid,
    pg_temp.file(
      pg_temp.line(1, 20, -4200, 'PAIEMENT GARAGE'), pg_temp.line(2, 6, -1000, 'CB HAIRCUT'),
      pg_temp.line(3, 5, -3000, 'VIR JOHN'), pg_temp.line(4, 4, -250, 'CB SNACK'),
      pg_temp.line(5, 3, -800, 'CB BOOKS'))),
  4,
  'the file completes what the bank gave'
);

select is(
  (select (balance_cents, expected_balance_cents)::text from public.accounts
   where id = current_setting('test.linked')::uuid),
  (44950, 42950)::text,
  'both balances of the bank move'
);

select is(
  (select array_agg(distinct c.system_kind::text)
   from public.transactions t
   join public.transaction_splits s on s.transaction_id = t.id
   join public.categories c on c.id = s.category_id
   where t.raw_label = 'VIR JOHN'),
  array['transfer'],
  'a transfer finds its other side in another account'
);

-- The user sorts one of them, then the bank answers again.
select set_config('test.haircut',
  (select id::text from public.transactions where raw_label = 'CB HAIRCUT'), true);
select public.set_transaction_category(current_setting('test.haircut')::uuid,
  (select c.id from public.categories c
   join public.spaces s on s.id = c.space_id
   where s.personal_owner_id = '11111111-1111-1111-1111-111111111111'
     and c.system_kind is null
   order by c.id limit 1), false, false);

reset role;
set local role service_role;
select is(
  public.bank_ingest_transactions(current_setting('test.linked')::uuid, null,
    (select jsonb_agg(jsonb_build_object('provider_tx_id', x.id, 'fingerprint', x.id,
       'booked_at', current_date - x.days_ago, 'amount_cents', x.cents,
       'currency', 'EUR', 'raw_label', x.label, 'status', x.status))
     from (values
       ('b1', 20, -4200, 'CB GARAGE', 'booked'),
       ('b2', 7, -1000, 'CARTE 1234 HAIRCUT PARIS', 'booked'),
       ('b2', 7, -1000, 'CARTE 1234 HAIRCUT PARIS', 'booked'),
       ('b3', 5, -3000, 'VIREMENT', 'booked'),
       ('b4', 4, -250, 'SNACK', 'pending'),
       ('b5', 1, -990, 'CB TAXI', 'booked')
     ) as x (id, days_ago, cents, label, status))),
  1,
  'the bank only adds what the file did not have'
);
reset role;

select is(
  (select (t.provider_tx_id, t.booked_at, t.raw_label, t.import_id, s.source)::text
   from public.transactions t
   join public.transaction_splits s on s.transaction_id = t.id
   where t.id = current_setting('test.haircut')::uuid),
  ('b2', current_date - 7, 'CARTE 1234 HAIRCUT PARIS', null::uuid, 'manual')::text,
  'its own words replace those of the file, the category stays'
);

select is(
  (select array_agg(raw_label || ' ' || coalesce(provider_tx_id, '-') order by booked_at, raw_label)
   from public.transactions where account_id = current_setting('test.linked')::uuid),
  array['CB GARAGE b1', 'CARTE 1234 HAIRCUT PARIS b2', 'VIREMENT b3', 'CB SNACK -',
    'CB BOOKS -', 'CB TAXI b5'],
  'what may still change at the bank waits, and nothing comes twice'
);

set local role authenticated;
select public.undo_import('10000000-0000-0000-0000-000000000008');
select is(
  pg_temp.labels(current_setting('test.linked')),
  array['CB GARAGE', 'CARTE 1234 HAIRCUT PARIS', 'VIREMENT', 'CB TAXI'],
  'undoing leaves what the bank knows'
);

select * from finish();
rollback;
