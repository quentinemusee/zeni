-- Categories, rules, splits, card mirrors and internal transfers
-- (milestone 3).
begin;

create extension if not exists pgtap with schema extensions;

select plan(45);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice has two current accounts and a card at one bank.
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
values
  ('a0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main',
   'EUR', false),
  ('a0000000-0000-0000-0000-000000000002', current_setting('test.space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-2', 'savings', 'Savings',
   'EUR', false),
  ('a0000000-0000-0000-0000-000000000003', current_setting('test.space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-3', 'checking', 'Card',
   'EUR', true);

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'private') and c.relkind = 'r'),
  'RLS is enabled on every public and private table'
);

-- ---------------------------------------------------------------------------
-- Normalization and default categories
-- ---------------------------------------------------------------------------

select is(
  public.normalize_label('CB CARREFOUR 12/03 PARIS 15'),
  'CB CARREFOUR PARIS',
  'dates and numbers leave the label'
);

select is(
  public.normalize_label('Carte 01/01/25 Péage ESCOTA 4 CB*4972'),
  'CARTE PEAGE ESCOTA CB',
  'accents, card numbers and punctuation leave the label'
);

select is(public.normalize_label(null), '', 'a missing label normalizes to empty');

select is(
  (select count(*)::int from public.categories
   where space_id = current_setting('test.space')::uuid),
  (select count(*)::int from private.default_categories),
  'a new space gets the default categories'
);

select is(
  (select count(*)::int from public.categories
   where space_id = current_setting('test.space')::uuid
     and system_kind is not null),
  4,
  'with the four system categories'
);

select is(
  (select count(*)::int from public.categories c
   join public.categories p on p.id = c.parent_id
   where c.space_id = current_setting('test.space')::uuid
     and p.name_key = 'food'),
  6,
  'subcategories hang under their default parent'
);

-- ---------------------------------------------------------------------------
-- Sync: card mirrors, transfers, automatic categories (service_role)
-- ---------------------------------------------------------------------------

set local role service_role;

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  $$[
    {"fingerprint": "m1", "booked_at": "2026-12-01", "amount_cents": -1250,
     "currency": "EUR", "raw_label": "CARTE 01/12 CAFE 12", "status": "booked"},
    {"fingerprint": "m2", "booked_at": "2026-12-02", "amount_cents": -5000,
     "currency": "EUR", "raw_label": "VIR VERS EPARGNE", "status": "booked"},
    {"fingerprint": "m3", "booked_at": "2026-12-03", "amount_cents": -800,
     "currency": "EUR", "raw_label": "CB BOULANGERIE 03/12", "status": "booked"},
    {"fingerprint": "m4", "booked_at": "2026-12-04", "amount_cents": -900,
     "currency": "EUR", "raw_label": "CB BOULANGERIE 04/12", "status": "booked"}
  ]$$::jsonb
);

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null,
  $$[
    {"fingerprint": "s1", "booked_at": "2026-12-03", "amount_cents": 5000,
     "currency": "EUR", "raw_label": "VIR DE COURANT", "status": "booked"}
  ]$$::jsonb
);

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000003', null,
  $$[
    {"fingerprint": "c1", "booked_at": "2026-12-02", "amount_cents": -1250,
     "currency": "EUR", "raw_label": "CAFE", "status": "booked"},
    {"fingerprint": "c2", "booked_at": "2026-12-20", "amount_cents": -4200,
     "currency": "EUR", "raw_label": "LIBRAIRIE", "status": "booked"}
  ]$$::jsonb
);

select is(
  (select m.fingerprint from public.transactions c
   join public.transactions m on m.id = c.mirror_of
   where c.fingerprint = 'c1'),
  'm1',
  'a card payment repeated on the current account is a mirror'
);

select ok(
  (select mirror_of is null from public.transactions where fingerprint = 'c2'),
  'a card payment found nowhere else stays'
);

select ok(
  not exists (
    select 1 from public.transaction_splits s
    join public.transactions t on t.id = s.transaction_id
    where t.fingerprint = 'c1'
  ),
  'a mirror has no category'
);

select is(
  (select p.fingerprint from public.transactions t
   join public.transactions p on p.id = t.transfer_pair_id
   where t.fingerprint = 'm2'),
  's1',
  'a transfer between two accounts of the space is paired'
);

select results_eq(
  $$select t.fingerprint, c.system_kind::text
    from public.transaction_splits s
    join public.transactions t on t.id = s.transaction_id
    join public.categories c on c.id = s.category_id
    where t.fingerprint in ('m1', 'm2', 's1')
    order by t.fingerprint$$,
  $$values ('m1', 'uncategorized'), ('m2', 'transfer'), ('s1', 'transfer')$$,
  'paired transfers are internal transfers, the rest uncategorized'
);

-- ---------------------------------------------------------------------------
-- As Alice
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select set_config(
  'test.restaurants',
  (select id::text from public.categories where name_key = 'restaurants'),
  true
);
select set_config(
  'test.groceries',
  (select id::text from public.categories where name_key = 'groceries'),
  true
);

select is(
  (select count(*)::int from public.v_transactions),
  6,
  'Alice sees her transactions, mirrors left out'
);

select is(
  public.set_transaction_category(
    (select id from public.transactions where fingerprint = 'm1'),
    current_setting('test.restaurants')::uuid
  ),
  0,
  'Alice categorizes a transaction'
);

select results_eq(
  $$select match_kind::text, pattern, category_id
    from public.categorization_rules$$,
  $$values ('exact', 'CARTE CAFE', current_setting('test.restaurants')::uuid)$$,
  'the correction becomes an exact rule on the normalized label'
);

select results_eq(
  $$select category_id, manually_categorized from public.v_transactions
    where normalized_label = 'CARTE CAFE'$$,
  $$values (current_setting('test.restaurants')::uuid, true)$$,
  'the transaction shows its manual category'
);

select is(
  public.set_transaction_category(
    (select id from public.transactions where fingerprint = 'm3'),
    current_setting('test.groceries')::uuid,
    true,
    true
  ),
  1,
  'the correction can apply to the identical past transactions'
);

select is(
  (select category_id from public.v_transactions
   where id = (select id from public.transactions where fingerprint = 'm4')),
  current_setting('test.groceries')::uuid,
  'the identical transaction follows'
);

select lives_ok(
  $$select public.create_categorization_rule(
    current_setting('test.space')::uuid, 'librairie',
    (select id from public.categories where name_key = 'culture'))$$,
  'Alice adds a "contains" rule'
);

select throws_ok(
  $$select public.split_transaction(
    (select id from public.transactions where fingerprint = 'm1'),
    jsonb_build_array(
      jsonb_build_object('category_id', current_setting('test.restaurants'),
        'amount_cents', -1000),
      jsonb_build_object('category_id', current_setting('test.groceries'),
        'amount_cents', -200)))$$,
  '22023',
  null,
  'the parts must add up to the amount'
);

select throws_ok(
  $$select public.split_transaction(
    (select id from public.transactions where fingerprint = 'm1'),
    jsonb_build_array(
      jsonb_build_object('category_id', current_setting('test.restaurants'),
        'amount_cents', -1500),
      jsonb_build_object('category_id', current_setting('test.groceries'),
        'amount_cents', 250)))$$,
  '22023',
  null,
  'every part has the sign of the transaction'
);

select lives_ok(
  $$select public.split_transaction(
    (select id from public.transactions where fingerprint = 'm1'),
    jsonb_build_array(
      jsonb_build_object('category_id', current_setting('test.restaurants'),
        'amount_cents', -1000),
      jsonb_build_object('category_id', current_setting('test.groceries'),
        'amount_cents', -250)))$$,
  'Alice splits a transaction'
);

select results_eq(
  $$select split_count, category_id from public.v_transactions
    where id = (select id from public.transactions where fingerprint = 'm1')$$,
  $$values (2, null::uuid)$$,
  'a split transaction has no single category'
);

select set_config(
  'test.custom',
  public.create_category(
    current_setting('test.space')::uuid,
    (select id from public.categories where name_key = 'leisure'),
    'Board games', 'casino', '#ff8800'
  )::text,
  true
);

select results_eq(
  $$select name, color from public.categories
    where id = current_setting('test.custom')::uuid$$,
  $$values ('Board games', '#FF8800')$$,
  'Alice creates a subcategory'
);

select throws_ok(
  $$select public.create_category(current_setting('test.space')::uuid,
    current_setting('test.custom')::uuid, 'Too deep')$$,
  '23514',
  null,
  'categories have two levels only'
);

select throws_ok(
  $$select public.update_category(
    (select id from public.categories where system_kind = 'uncategorized'),
    'Other', null, null)$$,
  '42501',
  null,
  'system categories cannot change'
);

-- Groups: one colour for a group and its subcategories, a richer list, and
-- categories that move.

select results_eq(
  $$select name_key, color from public.categories
    where name_key in ('food', 'groceries', 'bakery') order by name_key$$,
  $$values ('bakery', '#FB8C00'), ('food', '#FB8C00'),
    ('groceries', '#FB8C00')$$,
  'a group and its subcategories share a colour'
);

select is(
  (select count(*)::int from public.categories c
   join public.categories p on p.id = c.parent_id
   where c.name_key in ('vet', 'childcare', 'hairdresser', 'work_meals')
     and p.name_key in ('pets', 'children', 'personal_care', 'work')),
  4,
  'the new groups come with their subcategories'
);

select lives_ok(
  $$select public.update_category(
    (select id from public.categories where name_key = 'leisure'),
    null, 'sports_esports', '#00acc1')$$,
  'Alice changes the colour of a group'
);

select results_eq(
  $$select coalesce(name_key, name), color from public.categories
    where name_key in ('leisure', 'outings')
       or id = current_setting('test.custom')::uuid
    order by 1$$,
  $$values ('Board games', '#FF8800'), ('leisure', '#00ACC1'),
    ('outings', '#00ACC1')$$,
  'its subcategories follow, but the one that had its own colour'
);

select lives_ok(
  $$select public.move_category(current_setting('test.custom')::uuid, null)$$,
  'Alice makes a subcategory a group'
);

select throws_ok(
  $$select public.move_category(
    (select id from public.categories where name_key = 'housing'),
    (select id from public.categories where name_key = 'food'))$$,
  '23514',
  null,
  'a group that has subcategories cannot become one'
);

select throws_ok(
  $$select public.move_category(current_setting('test.custom')::uuid,
    (select id from public.categories where system_kind = 'income'))$$,
  '23514',
  null,
  'nothing moves under a system category'
);

select public.move_category(
  current_setting('test.custom')::uuid,
  (select id from public.categories where name_key = 'leisure')
);

select is(
  (select p.name_key from public.categories c
   join public.categories p on p.id = c.parent_id
   where c.id = current_setting('test.custom')::uuid),
  'leisure',
  'and a group becomes a subcategory again'
);

select throws_ok(
  $$select public.delete_category(
    (select id from public.categories where name_key = 'groceries'))$$,
  '42501',
  null,
  'default categories are hidden, not deleted'
);

select lives_ok(
  $$select public.set_category_hidden(
    (select id from public.categories where name_key = 'education'), true)$$,
  'Alice hides a default category'
);

select lives_ok(
  $$select public.set_transaction_category(
    (select id from public.transactions where fingerprint = 'm2'),
    current_setting('test.custom')::uuid, false)$$,
  'Alice moves a transaction to her category'
);

select lives_ok(
  $$select public.delete_category(current_setting('test.custom')::uuid)$$,
  'Alice deletes her category'
);

select is(
  (select c.system_kind::text from public.v_transactions t
   join public.categories c on c.id = t.category_id
   where t.id = (select id from public.transactions where fingerprint = 'm2')),
  'transfer',
  'its transactions are categorized automatically again'
);

-- ---------------------------------------------------------------------------
-- New transactions follow the rules (service_role)
-- ---------------------------------------------------------------------------

reset role;
set local role service_role;

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  $$[
    {"fingerprint": "m5", "booked_at": "2026-12-10", "amount_cents": -1300,
     "currency": "EUR", "raw_label": "CARTE 10/12 CAFE 12", "status": "booked"},
    {"fingerprint": "m6", "booked_at": "2026-12-11", "amount_cents": -2000,
     "currency": "EUR", "raw_label": "LIBRAIRIE DU CENTRE", "status": "booked"}
  ]$$::jsonb
);

select results_eq(
  $$select t.fingerprint, c.name_key
    from public.transaction_splits s
    join public.transactions t on t.id = s.transaction_id
    join public.categories c on c.id = s.category_id
    where t.fingerprint in ('m5', 'm6')
    order by t.fingerprint$$,
  $$values ('m5', 'restaurants'), ('m6', 'culture')$$,
  'new transactions follow the exact, then the "contains" rules'
);

-- ---------------------------------------------------------------------------
-- As Bob
-- ---------------------------------------------------------------------------

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select is(
  (select count(*)::int from public.categories
   where space_id = current_setting('test.space')::uuid),
  0,
  'Bob does not see Alice''s categories'
);

select is(
  (select count(*)::int from public.v_transactions)
    + (select count(*)::int from public.transaction_splits)
    + (select count(*)::int from public.categorization_rules),
  0,
  'nor her transactions, splits and rules'
);

select throws_ok(
  $$select public.set_transaction_category(
    (select id from public.transactions where fingerprint = 'm1'),
    current_setting('test.restaurants')::uuid)$$,
  '42501',
  null,
  'Bob cannot categorize Alice''s transactions'
);

select throws_ok(
  $$select public.create_category(current_setting('test.space')::uuid, null,
    'Mine')$$,
  '42501',
  null,
  'nor add categories to her space'
);

select throws_ok(
  $$select public.move_category(current_setting('test.custom')::uuid, null)$$,
  '42501',
  null,
  'nor move them'
);

select * from finish();
rollback;
