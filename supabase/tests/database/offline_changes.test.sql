-- Changes made offline and sent late: once per id, a word per outcome, the
-- choice made by hand elsewhere stays.
begin;

create extension if not exists pgtap with schema extensions;

select plan(106);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home", which has a kitty kept by hand; Carol
-- is outside. Alice and Bob each have a bank account, Alice some cash.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('c1000000-0000-0000-0000-000000000000',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Bank A', 'FR',
   now() + interval '180 days'),
  ('c2000000-0000-0000-0000-000000000000',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Bank B', 'FR',
   now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
select v.id::uuid, s.id, v.connection::uuid, v.ref, 'checking', v.ref, 'EUR',
  false
from (values
  ('a0000000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
   'c1000000-0000-0000-0000-000000000000', 'alice-main'),
  ('b0000000-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222',
   'c2000000-0000-0000-0000-000000000000', 'bob-main')
) as v (id, owner, connection, ref)
join public.spaces s on s.personal_owner_id = v.owner::uuid;

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "f1", "booked_at": "2026-12-01", "amount_cents": -1250,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f2", "booked_at": "2026-12-02", "amount_cents": -9000,
     "raw_label": "COURSES", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f3", "booked_at": "2026-12-03", "amount_cents": -800,
     "raw_label": "FOURNIL", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f4", "booked_at": "2026-12-04", "amount_cents": -3000,
     "raw_label": "RESTO", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f5", "booked_at": "2026-12-05", "amount_cents": -1500,
     "raw_label": "MUSEE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f6", "booked_at": "2026-12-06", "amount_cents": -2000,
     "raw_label": "CINEMA", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f7", "booked_at": "2026-12-07", "amount_cents": -100,
     "raw_label": "ATTENTE", "currency": "EUR", "status": "pending"}]'
);
select public.bank_ingest_transactions(
  'b0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "t1", "booked_at": "2026-12-07", "amount_cents": -3000,
     "raw_label": "TAXI", "currency": "EUR", "status": "booked"}]'
);
reset role;

select set_config('test.' || lower(raw_label), id::text, true)
from public.transactions;

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.b_space', id::text, true) from public.spaces
where personal_owner_id = '22222222-2222-2222-2222-222222222222';

-- Whoever asks from now on.
create function pg_temp.i_am(p_user text)
returns void
language sql
as $$
  select set_config('request.jwt.claims',
    case when p_user is null then '{"role": "authenticated"}'
      else json_build_object('sub', p_user, 'role', 'authenticated')::text end,
    true);
$$;

-- What the tests look at, whatever the caller may read.
create function pg_temp.category(p_space text, p_key text)
returns uuid
language sql
security definer
set search_path = ''
as $$
  select id from public.categories
  where space_id = p_space::uuid and name_key = p_key;
$$;

-- The parts of a transaction: categories, amounts and who chose.
create function pg_temp.parts(p_transaction text)
returns text
language sql
security definer
set search_path = ''
as $$
  select coalesce(string_agg(
    c.name_key || ' ' || s.amount_cents || ' ' || s.source,
    ', ' order by c.name_key, s.amount_cents), '')
  from public.transaction_splits s
  join public.categories c on c.id = s.category_id
  where s.transaction_id = p_transaction::uuid;
$$;

-- Changes with any write: the version of the transaction and its rows.
create function pg_temp.print(p_transaction text)
returns text
language sql
security definer
set search_path = ''
as $$
  select t.version || ' ' || coalesce(
    (select string_agg(s.id::text, ',' order by s.id)
     from public.transaction_splits s where s.transaction_id = t.id), '')
  from public.transactions t where t.id = p_transaction::uuid;
$$;

create function pg_temp.hits(p_pattern text)
returns integer
language sql
security definer
set search_path = ''
as $$
  select coalesce(sum(hits), 0)::integer from public.categorization_rules
  where pattern = p_pattern;
$$;

-- The words stored for an id, one per user.
create function pg_temp.stored(p_operation text)
returns text
language sql
security definer
set search_path = ''
as $$
  select coalesce(string_agg(kind || ' ' || outcome, ', ' order by user_id), '')
  from public.applied_changes where operation_id = p_operation::uuid;
$$;

create function pg_temp.account(p_account text)
returns public.accounts
language sql
security definer
set search_path = ''
as $$ select * from public.accounts where id = p_account::uuid; $$;

-- [{category_id, amount_cents}] from a category of Alice and an amount.
create function pg_temp.part(p_key text, p_cents bigint)
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'category_id', pg_temp.category(current_setting('test.a_space'), p_key),
    'amount_cents', p_cents);
$$;

set local role authenticated;
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select set_config('test.home', public.create_shared_space('Home')::text, true);
select set_config('test.cash', public.create_manual_account(
  current_setting('test.a_space')::uuid, 'Cash', 'checking', 5200)::text, true);
select set_config('test.kitty', public.create_manual_account(
  current_setting('test.home')::uuid, 'Kitty', 'checking', 10000)::text, true);
reset role;
insert into public.space_members (space_id, user_id)
values (current_setting('test.home')::uuid, '22222222-2222-2222-2222-222222222222');
-- The cash was counted ten days ago.
update public.accounts set balance_at = now() - interval '10 days'
where id = current_setting('test.cash')::uuid;

set local role authenticated;
select public.import_lines(
  'f0000000-0000-0000-0000-000000000001', current_setting('test.kitty')::uuid,
  jsonb_build_array(jsonb_build_object('line', 1, 'booked_at', current_date - 2,
    'amount_cents', -700, 'raw_label', 'PAIN', 'choice', 'new')));
reset role;
select set_config('test.pain', id::text, true) from public.transactions
where raw_label = 'PAIN';

-- ---------------------------------------------------------------------------
-- Who may ask
-- ---------------------------------------------------------------------------

select ok(
  (select c.relrowsecurity from pg_class c
   where c.oid = 'public.applied_changes'::regclass)
  and not exists (
    select from pg_policies
    where schemaname = 'public' and tablename = 'applied_changes'),
  'the answers already given are closed by RLS, with no policy'
);

select ok(
  not has_table_privilege('anon', 'public.applied_changes', 'select')
  and not has_table_privilege('authenticated', 'public.applied_changes', 'select')
  and not has_table_privilege('authenticated', 'public.applied_changes', 'insert')
  and not has_table_privilege('authenticated', 'public.applied_changes', 'update')
  and not has_table_privilege('authenticated', 'public.applied_changes', 'delete'),
  'neither anon nor the app reads or writes them'
);

select ok(
  not has_function_privilege('anon',
    'public.sort_transaction_once(uuid, uuid, uuid, uuid, boolean, jsonb)', 'execute')
  and not has_function_privilege('anon',
    'public.split_transaction_once(uuid, uuid, uuid, jsonb, jsonb)', 'execute')
  and not has_function_privilege('anon',
    'public.set_manual_balance_once(uuid, uuid, uuid, bigint, bigint, timestamptz)',
    'execute')
  and not has_function_privilege('anon', 'public.offline_kinds()', 'execute'),
  'anon sends no late change'
);

select ok(
  not has_function_privilege('authenticated',
    'private.sort_once(uuid, uuid, boolean, jsonb)', 'execute')
  and not has_function_privilege('authenticated',
    'private.split_once(uuid, jsonb, jsonb)', 'execute')
  and not has_function_privilege('authenticated',
    'private.balance_once(uuid, bigint, bigint, timestamptz)', 'execute')
  and not has_function_privilege('authenticated',
    'private.claim_change(uuid, text)', 'execute')
  and not has_function_privilege('authenticated',
    'private.answer_change(uuid, text)', 'execute'),
  'the app only calls the functions that claim an id'
);

set local role anon;
select throws_ok(
  $$select public.offline_kinds()$$, '42501', null,
  'anon does not even learn what the server takes'
);
select throws_ok(
  $$select public.sort_transaction_once(gen_random_uuid(), null,
    current_setting('test.cafe')::uuid, null)$$,
  '42501', null, 'anon sorts nothing'
);
select throws_ok(
  $$select count(*) from public.applied_changes$$, '42501', null,
  'anon reads no answer'
);

set local role authenticated;
select pg_temp.i_am(null);
select throws_ok(
  $$select public.sort_transaction_once(gen_random_uuid(), null,
    current_setting('test.cafe')::uuid, null)$$,
  '42501', 'not signed in', 'a call without a user is an error, not a word'
);
select throws_ok(
  $$select public.split_transaction_once(gen_random_uuid(), null,
    current_setting('test.cafe')::uuid, '[]')$$,
  '42501', 'not signed in', 'for a split too'
);
select throws_ok(
  $$select public.set_manual_balance_once(gen_random_uuid(), null,
    current_setting('test.cash')::uuid, 1)$$,
  '42501', 'not signed in', 'and for a balance'
);

select pg_temp.i_am('11111111-1111-1111-1111-111111111111');

select is(
  public.offline_kinds(),
  array['sort', 'split', 'balance', 'read', 'share', 'settle'],
  'the server tells the kinds of change it takes late'
);

select throws_ok(
  $$select count(*) from public.applied_changes$$, '42501', null,
  'a signed-in user reads no answer either'
);

-- ---------------------------------------------------------------------------
-- Sorting
-- ---------------------------------------------------------------------------

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    false, '[]'),
  'applied',
  'sort: a transaction that was to sort is sorted'
);
select is(
  pg_temp.parts(current_setting('test.cafe')), 'restaurants -1250 manual',
  'by hand, as online'
);
select is(pg_temp.hits('CAFE'), 1, 'and the rule is learnt');
select is(
  pg_temp.stored('0c000000-0000-0000-0000-000000000001'), 'sort applied',
  'the word is stored under the id'
);

select set_config('test.print', pg_temp.print(current_setting('test.cafe')), true);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    false, '[]'),
  'applied',
  'sort: the same id again answers the same word'
);
select ok(
  pg_temp.print(current_setting('test.cafe')) = current_setting('test.print')
  and pg_temp.hits('CAFE') = 1,
  'and writes nothing: the rule does not count twice'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000002',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    false, '[]'),
  'applied',
  'sort: a new id for a choice already there is applied'
);
select ok(
  pg_temp.print(current_setting('test.cafe')) = current_setting('test.print')
  and pg_temp.hits('CAFE') = 1,
  'without a write: the first answer got lost, the phone asked again'
);

-- Asked for the identical past transactions too, the choice already there
-- is made again: online it learns and reaches them, so it does here.
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000a',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    true, '[]'),
  'applied',
  'sort: a choice already there, asked for the past too, is applied'
);
select is(
  pg_temp.hits('CAFE'), 2,
  'as online: the rule is learnt, the past is reached'
);

-- Alice chooses something else on another phone.
select public.set_transaction_category(
  current_setting('test.cafe')::uuid,
  pg_temp.category(current_setting('test.a_space'), 'culture'));

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    false, '[]'),
  'applied',
  'sort: an id already answered keeps its word'
);
select is(
  pg_temp.parts(current_setting('test.cafe')), 'culture -1250 manual',
  'and does not undo what came after it'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000003',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false,
    jsonb_build_array(pg_temp.part('restaurants', -1250))),
  'kept',
  'sort: sorted by hand elsewhere since the phone looked, their choice stays'
);
select is(
  pg_temp.parts(current_setting('test.cafe')), 'culture -1250 manual',
  'nothing moved'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000003',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false, null),
  'kept',
  'sort: the same id answers kept again, even asked to force'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000004',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false,
    jsonb_build_array(jsonb_build_object('category_id',
      pg_temp.category(current_setting('test.a_space'), 'culture')))),
  'applied',
  'sort: what the phone had seen is still there (a category alone is enough)'
);
select is(
  pg_temp.parts(current_setting('test.cafe')), 'groceries -1250 manual',
  'the choice is written'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000005',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants')),
  'applied',
  'sort: without what was seen, the change is forced'
);
select is(
  pg_temp.parts(current_setting('test.cafe')), 'restaurants -1250 manual',
  'over the choice made by hand'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000008',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.attente')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false, '[]'),
  'applied',
  'sort: a pending transaction is sorted'
);

-- A rule sorts two transactions, and the bank replaces what was pending; the
-- phone had seen them to sort.
select public.create_categorization_rule(
  current_setting('test.a_space')::uuid, 'FOURNIL',
  pg_temp.category(current_setting('test.a_space'), 'culture'));
set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "f8", "booked_at": "2026-12-08", "amount_cents": -900,
     "raw_label": "FOURNIL", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f9", "booked_at": "2026-12-09", "amount_cents": -950,
     "raw_label": "FOURNIL", "currency": "EUR", "status": "booked"}]'
);
set local role authenticated;

select is(
  (select string_agg(pg_temp.parts(t.id::text), ' / ' order by t.booked_at)
   from public.transactions t where t.raw_label = 'FOURNIL'
     and t.booked_at > '2026-12-03'),
  'culture -900 auto / culture -950 auto',
  'a rule sorted two transactions meanwhile'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000006',
    '11111111-1111-1111-1111-111111111111',
    (select id from public.transactions where fingerprint = 'f8'),
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    true, '[]'),
  'applied',
  'sort: what a rule chose meanwhile gives way'
);
select is(
  (select string_agg(pg_temp.parts(t.id::text), ' / ' order by t.booked_at)
   from public.transactions t where t.raw_label = 'FOURNIL'
     and t.booked_at > '2026-12-03'),
  'groceries -900 manual / groceries -950 auto',
  'and the identical transactions follow when asked'
);

-- Gone: missing, replaced, hidden, out of reach.
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000009',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.attente')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'culture'),
    false, '[]'),
  'gone_transaction',
  'sort: the bank replaced the pending transaction meanwhile, it is gone'
);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000007',
    '11111111-1111-1111-1111-111111111111',
    gen_random_uuid(),
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false, '[]'),
  'gone_transaction',
  'sort: a transaction that does not exist is gone'
);

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000a',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.resto')::uuid,
    pg_temp.category(current_setting('test.b_space'), 'restaurants'),
    false, '[]'),
  'gone_transaction',
  'sort: the hidden transaction of another answers like a missing one'
);

select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select public.set_account_visibility(
  'a0000000-0000-0000-0000-000000000001', current_setting('test.home')::uuid,
  'balance');
select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000b',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.resto')::uuid,
    pg_temp.category(current_setting('test.b_space'), 'restaurants'),
    false, '[]'),
  'gone_transaction',
  'sort: so does one of an account whose balance alone is shown'
);

select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select public.set_account_visibility(
  'a0000000-0000-0000-0000-000000000001', current_setting('test.home')::uuid,
  'full');
select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  (select count(*)::int from public.v_transactions
   where id = current_setting('test.resto')::uuid),
  1,
  'Bob now sees the transactions of Alice'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000c',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.resto')::uuid,
    pg_temp.category(current_setting('test.home'), 'restaurants'),
    false, '[]'),
  'gone_transaction',
  'sort: seeing a transaction is not sorting it'
);
select is(
  pg_temp.parts(current_setting('test.resto')), 'uncategorized -3000 auto',
  'it is untouched'
);

select pg_temp.i_am('44444444-4444-4444-4444-444444444444');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000d',
    '44444444-4444-4444-4444-444444444444',
    current_setting('test.pain')::uuid,
    pg_temp.category(current_setting('test.home'), 'groceries'),
    false, '[]'),
  'gone_transaction',
  'sort: who is not a member of the space finds nothing'
);

-- A member of the space sorts what the kitty paid.
select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000e',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.pain')::uuid,
    pg_temp.category(current_setting('test.home'), 'groceries'),
    false, '[]'),
  'applied',
  'sort: a member sorts a transaction of the shared space'
);
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000f',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.pain')::uuid,
    pg_temp.category(current_setting('test.home'), 'restaurants'),
    false, '[]'),
  'kept',
  'sort: the choice another member made by hand meanwhile stays'
);

-- The category.
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000010',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.resto')::uuid, gen_random_uuid(), false, '[]'),
  'gone_category',
  'sort: a deleted category is gone'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000011',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.resto')::uuid,
    pg_temp.category(current_setting('test.home'), 'restaurants'),
    false, '[]'),
  'gone_category',
  'sort: so is a category of another space'
);

-- Fully shared meanwhile: sorted from its space only.
select public.share_expense(
  current_setting('test.courses')::uuid, current_setting('test.home')::uuid);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000012',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.courses')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'groceries'),
    false, '[]'),
  'refused',
  'sort: an expense fully shared meanwhile refuses'
);
select is(
  pg_temp.stored('0c000000-0000-0000-0000-000000000012'), 'sort refused',
  'the refusal is stored too'
);

-- Whose change.
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000013',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.resto')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'restaurants'),
    false, '[]'),
  'not_yours',
  'sort: a change kept by another user of the phone is not sent'
);
select ok(
  pg_temp.parts(current_setting('test.resto')) = 'uncategorized -3000 auto'
  and pg_temp.stored('0c000000-0000-0000-0000-000000000013') = '',
  'nothing is written, nothing is stored'
);

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000001',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.taxi')::uuid,
    pg_temp.category(current_setting('test.b_space'), 'transport'),
    false, '[]'),
  'applied',
  'sort: the id of another user is a new change for Bob, on what he reaches'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000003',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.b_space'), 'transport'),
    false, null),
  'gone_transaction',
  'sort: and tells him nothing of what Alice got under it'
);
select is(
  pg_temp.stored('0c000000-0000-0000-0000-000000000003'),
  'sort kept, sort gone_transaction',
  'each user has their own answers'
);
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');

-- Errors that are not words.
select throws_ok(
  $$select public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000014',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'culture'),
    false, '{"category_id": "x"}')$$,
  '22023', null,
  'sort: what the phone saw must be a list'
);
select is(
  pg_temp.stored('0c000000-0000-0000-0000-000000000014'), '',
  'an error leaves no claim'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000014',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid,
    pg_temp.category(current_setting('test.a_space'), 'culture'),
    false, jsonb_build_array(pg_temp.part('restaurants', -1250))),
  'applied',
  'so the same id can be sent again'
);

select throws_ok(
  $$select public.split_transaction_once(
    '0c000000-0000-0000-0000-000000000014',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cafe')::uuid, '[]')$$,
  '22023', 'this id belongs to another kind of change',
  'an id is not used for two kinds of change'
);

-- ---------------------------------------------------------------------------
-- Splitting
-- ---------------------------------------------------------------------------

select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -1000), pg_temp.part('restaurants', -500)),
    '[]'),
  'applied',
  'split: a transaction is split'
);
select is(
  pg_temp.parts(current_setting('test.musee')),
  'culture -1000 manual, restaurants -500 manual',
  'in the parts asked'
);

select set_config('test.print', pg_temp.print(current_setting('test.musee')), true);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -1000), pg_temp.part('restaurants', -500)),
    '[]'),
  'applied',
  'split: the same id again answers the same word'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000002',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('restaurants', -500), pg_temp.part('culture', -1000)),
    '[]'),
  'applied',
  'split: a new id for the parts already there is applied'
);
select is(
  pg_temp.print(current_setting('test.musee')), current_setting('test.print'),
  'neither wrote anything'
);

select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000003',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -700), pg_temp.part('groceries', -800)),
    '[]'),
  'kept',
  'split: split by hand elsewhere since the phone looked, their parts stay'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000004',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -700), pg_temp.part('groceries', -800)),
    jsonb_build_array(
      pg_temp.part('culture', -900), pg_temp.part('restaurants', -600))),
  'kept',
  'split: the same categories with other amounts are another choice'
);
select is(
  pg_temp.print(current_setting('test.musee')), current_setting('test.print'),
  'nothing moved'
);

select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000005',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -700), pg_temp.part('groceries', -800)),
    jsonb_build_array(
      pg_temp.part('restaurants', -500), pg_temp.part('culture', -1000))),
  'applied',
  'split: what the phone had seen is still there'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000006',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.musee')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -1400), pg_temp.part('groceries', -100))),
  'applied',
  'split: without what was seen, the change is forced'
);
select is(
  pg_temp.parts(current_setting('test.musee')),
  'culture -1400 manual, groceries -100 manual',
  'the last parts are written'
);

select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000007',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cinema')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -1000), pg_temp.part('groceries', -900)),
    '[]'),
  'refused',
  'split: parts that do not add up refuse'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000008',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.courses')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -4000), pg_temp.part('groceries', -5000)),
    '[]'),
  'refused',
  'split: so does an expense fully shared meanwhile'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000009',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cinema')::uuid,
    jsonb_build_array(
      pg_temp.part('culture', -1000),
      jsonb_build_object('category_id', gen_random_uuid(), 'amount_cents', -1000)),
    '[]'),
  'gone_category',
  'split: a part in a deleted category is gone'
);
select is(
  pg_temp.parts(current_setting('test.cinema')), 'uncategorized -2000 auto',
  'nothing is written'
);

select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-00000000000a',
    '11111111-1111-1111-1111-111111111111',
    gen_random_uuid(), jsonb_build_array(pg_temp.part('culture', -1000)), '[]'),
  'gone_transaction',
  'split: a transaction that does not exist is gone'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-00000000000b',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.cinema')::uuid,
    jsonb_build_array(pg_temp.part('culture', -2000)), '[]'),
  'not_yours',
  'split: a change kept by another user is not sent'
);
select is(
  pg_temp.stored('5c000000-0000-0000-0000-00000000000b'), '',
  'nor stored'
);

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000001',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.cinema')::uuid,
    jsonb_build_array(jsonb_build_object('category_id',
      pg_temp.category(current_setting('test.home'), 'culture'),
      'amount_cents', -2000)),
    '[]'),
  'gone_transaction',
  'split: Bob, who sees the transaction of Alice, does not split it'
);
select pg_temp.i_am('44444444-4444-4444-4444-444444444444');
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-00000000000c',
    '44444444-4444-4444-4444-444444444444',
    current_setting('test.pain')::uuid,
    jsonb_build_array(jsonb_build_object('category_id',
      pg_temp.category(current_setting('test.home'), 'culture'),
      'amount_cents', -700)),
    '[]'),
  'gone_transaction',
  'split: who is not a member of the space finds nothing'
);

-- ---------------------------------------------------------------------------
-- The balance of an account kept by hand
-- ---------------------------------------------------------------------------

select pg_temp.i_am('11111111-1111-1111-1111-111111111111');

select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 4000, 5200, now() + interval '1 hour'),
  'applied',
  'balance: the balance noted offline is set'
);
select results_eq(
  $$select a.balance_cents, a.name, a.kind::text, a.balance_at = now()
    from pg_temp.account(current_setting('test.cash')) a$$,
  $$values (4000::bigint, 'Cash', 'checking', true)$$,
  'the balance alone, never of a moment to come'
);

select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000002',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 3500, 4000, now() - interval '3 days'),
  'applied',
  'balance: a balance noted before the one it replaces is set too'
);
select is(
  (pg_temp.account(current_setting('test.cash'))).balance_at,
  now() + interval '1 microsecond',
  'its time comes just after the one it replaces'
);

-- Alice changes the balance and the name on another phone.
select public.update_manual_account(
  current_setting('test.cash')::uuid, 'Wallet', 'checking', 6000);

select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 4000, 5200, now()),
  'applied',
  'balance: the same id again answers the same word'
);
select is(
  (pg_temp.account(current_setting('test.cash'))).balance_cents, 6000::bigint,
  'and writes nothing'
);

select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000003',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 4500, 3500, now()),
  'kept',
  'balance: changed elsewhere since the phone looked, their balance stays'
);
select results_eq(
  $$select a.balance_cents, a.name
    from pg_temp.account(current_setting('test.cash')) a$$,
  $$values (6000::bigint, 'Wallet')$$,
  'nothing moved'
);

select set_config('test.at',
  (pg_temp.account(current_setting('test.cash'))).balance_at::text, true);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000004',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 6000, 3500, now()),
  'applied',
  'balance: a new id for the balance already there is applied'
);
select is(
  (pg_temp.account(current_setting('test.cash'))).balance_at::text,
  current_setting('test.at'),
  'without a write'
);

select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000005',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 4500),
  'applied',
  'balance: without what was seen, the change is forced'
);
select results_eq(
  $$select a.balance_cents, a.name
    from pg_temp.account(current_setting('test.cash')) a$$,
  $$values (4500::bigint, 'Wallet')$$,
  'the name on the server stays'
);

-- A file gives a balance, then a balance noted earlier arrives.
select public.import_lines(
  'f0000000-0000-0000-0000-000000000002', current_setting('test.cash')::uuid,
  jsonb_build_array(jsonb_build_object('line', 1, 'booked_at', current_date - 1,
    'amount_cents', -300, 'raw_label', 'MARCHE', 'choice', 'new')),
  4200);
select ok(
  (pg_temp.account(current_setting('test.cash'))).balance_at = (
    select i.balance_at from public.account_imports i
    where i.id = 'f0000000-0000-0000-0000-000000000002'),
  'a file gave its balance to the account'
);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000006',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.cash')::uuid, 3900, 4200, now() - interval '2 days'),
  'applied',
  'balance: a balance noted by hand replaces the one of a file'
);
reset role;
select is(
  private.counted_until(pg_temp.account(current_setting('test.cash'))),
  (pg_temp.account(current_setting('test.cash'))).balance_at::date,
  'the balance is no longer the one of the file'
);
set local role authenticated;
select public.undo_import('f0000000-0000-0000-0000-000000000002');
select is(
  (pg_temp.account(current_setting('test.cash'))).balance_cents, 3900::bigint,
  'taking the file back leaves the balance noted by hand'
);

-- Gone, refused, not yours.
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000007',
    '11111111-1111-1111-1111-111111111111',
    gen_random_uuid(), 100, 0, now()),
  'gone_account',
  'balance: an account that does not exist is gone'
);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000008',
    '11111111-1111-1111-1111-111111111111',
    'a0000000-0000-0000-0000-000000000001', 100, 0, now()),
  'refused',
  'balance: an account linked to a bank refuses'
);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000009',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.cash')::uuid, 100, 3900, now()),
  'not_yours',
  'balance: a change kept by another user is not sent'
);
select ok(
  (pg_temp.account(current_setting('test.cash'))).balance_cents = 3900
  and pg_temp.stored('ba000000-0000-0000-0000-000000000009') = '',
  'nothing is written, nothing is stored'
);

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-00000000000a',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.cash')::uuid, 100, 3900, now()),
  'gone_account',
  'balance: the account of another answers like a missing one'
);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-00000000000b',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.kitty')::uuid, 8800,
    (pg_temp.account(current_setting('test.kitty'))).balance_cents, now()),
  'applied',
  'balance: a member notes the balance of the kitty of the space'
);

select pg_temp.i_am('44444444-4444-4444-4444-444444444444');
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-00000000000c',
    '44444444-4444-4444-4444-444444444444',
    current_setting('test.kitty')::uuid, 1, 8800, now()),
  'gone_account',
  'balance: who is not a member of the space finds nothing'
);

-- ---------------------------------------------------------------------------
-- Bob leaves the space with changes still on his phone
-- ---------------------------------------------------------------------------

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select public.leave_space(current_setting('test.home')::uuid);

select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-000000000020',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.pain')::uuid,
    pg_temp.category(current_setting('test.home'), 'culture'),
    false, null),
  'gone_transaction',
  'sort: who left the space no longer sorts its transactions'
);
select is(
  public.split_transaction_once(
    '5c000000-0000-0000-0000-000000000020',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.pain')::uuid,
    jsonb_build_array(jsonb_build_object('category_id',
      pg_temp.category(current_setting('test.home'), 'culture'),
      'amount_cents', -700))),
  'gone_transaction',
  'split: nor splits them'
);
select is(
  public.set_manual_balance_once(
    'ba000000-0000-0000-0000-000000000020',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.kitty')::uuid, 1),
  'gone_account',
  'balance: nor notes the balance of its accounts'
);
select is(
  public.sort_transaction_once(
    '0c000000-0000-0000-0000-00000000000e',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.pain')::uuid,
    pg_temp.category(current_setting('test.home'), 'groceries'),
    false, '[]'),
  'applied',
  'what was answered before leaving keeps its word'
);
select ok(
  pg_temp.parts(current_setting('test.pain')) = 'groceries -700 manual'
  and (pg_temp.account(current_setting('test.kitty'))).balance_cents = 8800,
  'the space keeps what its members left'
);

select * from finish();
rollback;
