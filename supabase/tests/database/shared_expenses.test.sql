-- Shared expenses: marking, visibility, shares, balance, settlements
-- (milestone 7).
begin;

create extension if not exists pgtap with schema extensions;

select plan(47);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; Carol is outside; Alice, Bob and Dan
-- share "Trip".
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}'),
  ('55555555-5555-5555-5555-555555555555', 'dan@example.com', '{}');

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
select v.id::uuid, s.id, v.connection::uuid, v.ref, v.kind::public.account_kind,
  v.ref, 'EUR', false
from (values
  ('a0000000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
   'c1000000-0000-0000-0000-000000000000', 'alice-main', 'checking'),
  ('a0000000-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111',
   'c1000000-0000-0000-0000-000000000000', 'alice-savings', 'savings'),
  ('b0000000-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222',
   'c2000000-0000-0000-0000-000000000000', 'bob-main', 'checking')
) as v (id, owner, connection, ref, kind)
join public.spaces s on s.personal_owner_id = v.owner::uuid;

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "c1", "booked_at": "2026-12-05", "amount_cents": -9000,
     "raw_label": "COURSES", "currency": "EUR", "status": "booked"},
    {"fingerprint": "r1", "booked_at": "2026-12-06", "amount_cents": -3001,
     "raw_label": "RESTO", "currency": "EUR", "status": "booked"},
    {"fingerprint": "h1", "booked_at": "2026-12-07", "amount_cents": -9000,
     "raw_label": "HOTEL", "currency": "EUR", "status": "booked"},
    {"fingerprint": "e1", "booked_at": "2026-12-08", "amount_cents": -2000,
     "raw_label": "CINEMA", "currency": "EUR", "status": "booked"},
    {"fingerprint": "x1", "booked_at": "2026-12-08", "amount_cents": -1500,
     "raw_label": "MUSEE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "p1", "booked_at": "2026-12-09", "amount_cents": -100,
     "raw_label": "WAIT", "currency": "EUR", "status": "pending"}]'
);
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null,
  '[{"fingerprint": "s1", "booked_at": "2026-12-05", "amount_cents": -500,
     "raw_label": "EPARGNE", "currency": "EUR", "status": "booked"}]'
);
select public.bank_ingest_transactions(
  'b0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "t1", "booked_at": "2026-12-07", "amount_cents": -3000,
     "raw_label": "TAXI", "currency": "EUR", "status": "booked"}]'
);
reset role;

select set_config('test.' || lower(raw_label), id::text, true)
from public.transactions
where account_id in (
  'a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002',
  'b0000000-0000-0000-0000-000000000001');

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select set_config('test.home', public.create_shared_space('Home')::text, true);
select set_config('test.trip', public.create_shared_space('Trip')::text, true);
reset role;
insert into public.space_members (space_id, user_id)
values
  (current_setting('test.home')::uuid, '22222222-2222-2222-2222-222222222222'),
  (current_setting('test.trip')::uuid, '22222222-2222-2222-2222-222222222222'),
  (current_setting('test.trip')::uuid, '55555555-5555-5555-5555-555555555555');

-- ---------------------------------------------------------------------------
-- Marking
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is_empty(
  $$select 1 from public.transactions where id = current_setting('test.courses')::uuid$$,
  'Bob does not see Alice''s hidden personal transactions'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.home')::uuid)$$,
  '42501', null,
  'only the account holder shares an expense'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.share_expense(current_setting('test.wait')::uuid,
    current_setting('test.home')::uuid)$$,
  '22023', null,
  'a pending transaction cannot be shared'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.epargne')::uuid,
    current_setting('test.home')::uuid)$$,
  '22023', null,
  'only current accounts pay shared expenses'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.a_space')::uuid)$$,
  '42501', null,
  'an expense is shared with a shared space only'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.home')::uuid, -9001)$$,
  '22023', null,
  'the shared part stays within the transaction'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.home')::uuid, null, null,
    '[{"user_id": "11111111-1111-1111-1111-111111111111", "amount_cents": -9000},
      {"user_id": "44444444-4444-4444-4444-444444444444", "amount_cents": 0}]')$$,
  '22023', null,
  'shares go to members only'
);

select throws_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.home')::uuid, null, null,
    '[{"user_id": "11111111-1111-1111-1111-111111111111", "amount_cents": -4000}]')$$,
  '22023', null,
  'shares add up to the expense'
);

select lives_ok(
  $$select public.share_expense(current_setting('test.courses')::uuid,
    current_setting('test.home')::uuid)$$,
  'Alice shares her groceries with Home'
);

select results_eq(
  $$select user_id, amount_cents from public.shared_expense_shares
    where transaction_id = current_setting('test.courses')::uuid order by user_id$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, -4500::bigint),
           ('22222222-2222-2222-2222-222222222222'::uuid, -4500::bigint)$$,
  'by default, members get equal shares'
);

select is_empty(
  $$select 1 from public.v_budget_flows
    where transaction_id = current_setting('test.courses')::uuid
      and space_id = current_setting('test.a_space')::uuid$$,
  'the shared part leaves Alice''s personal budget'
);

-- ---------------------------------------------------------------------------
-- What Bob and Carol see
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select results_eq(
  $$select space_id, shared_space_id, paid_by from public.v_transactions
    where id = current_setting('test.courses')::uuid$$,
  $$select current_setting('test.home')::uuid, current_setting('test.home')::uuid,
    '11111111-1111-1111-1111-111111111111'::uuid$$,
  'Bob sees the shared expense in Home, paid by Alice'
);

select is_empty(
  $$select 1 from public.accounts
    where id = 'a0000000-0000-0000-0000-000000000001'$$,
  'Bob still does not see Alice''s account'
);

select is_empty(
  $$select 1 from public.transactions where id = current_setting('test.resto')::uuid$$,
  'nor her other transactions'
);

select results_eq(
  $$select sum(amount_cents)::bigint from public.v_budget_flows
    where space_id = current_setting('test.home')::uuid$$,
  $$values (-9000::bigint)$$,
  'the expense counts in Home''s budget for Bob'
);

select results_eq(
  $$select user_id, net_cents from public.space_balance(
    current_setting('test.home')::uuid) order by user_id$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, 4500::bigint),
           ('22222222-2222-2222-2222-222222222222'::uuid, -4500::bigint)$$,
  'Alice advanced Bob''s share'
);

select results_eq(
  $$select from_user, to_user, amount_cents from public.space_settle_plan(
    current_setting('test.home')::uuid)$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid,
    '11111111-1111-1111-1111-111111111111'::uuid, 4500::bigint)$$,
  'Bob owes Alice 45 €'
);

select lives_ok(
  $$select public.set_shared_expense_category(current_setting('test.courses')::uuid,
    (select id from public.categories
     where space_id = current_setting('test.home')::uuid
       and system_kind = 'uncategorized'))$$,
  'any member categorizes a shared expense in the space'
);

select throws_ok(
  $$select public.set_shared_expense_shares(current_setting('test.courses')::uuid, null)$$,
  '42501', null,
  'only the payer divides the expense'
);

select throws_ok(
  $$select public.unshare_expense(current_setting('test.courses')::uuid)$$,
  '42501', null,
  'only the payer takes it back'
);

select throws_ok(
  $$insert into public.shared_expenses
    (transaction_id, space_id, amount_cents, payer_id, balanced)
    values (current_setting('test.taxi')::uuid, current_setting('test.home')::uuid,
      -3000, '22222222-2222-2222-2222-222222222222', true)$$,
  '42501', null,
  'members do not write shared expenses directly'
);

select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select is_empty(
  $$select 1 from public.transactions where id = current_setting('test.courses')::uuid$$,
  'Carol, outside the space, sees nothing'
);

select is_empty(
  $$select 1 from public.shared_expense_shares$$,
  'nor any share'
);

select throws_ok(
  $$select * from public.space_balance(current_setting('test.home')::uuid)$$,
  '42501', null,
  'nor the balance'
);

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

-- Bob pays Alice back by transfer: both legs come with the next syncs, on
-- accounts that Home sees in full (see private_matches.test.sql for others).
reset role;
insert into public.account_visibilities (account_id, space_id, level)
values
  ('a0000000-0000-0000-0000-000000000001', current_setting('test.home')::uuid,
   'full'),
  ('b0000000-0000-0000-0000-000000000001', current_setting('test.home')::uuid,
   'full');
set local role service_role;
select public.bank_ingest_transactions(
  'b0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "v1", "booked_at": "2026-12-10", "amount_cents": -4500,
     "raw_label": "VIR ALICE", "currency": "EUR", "status": "booked"}]'
);
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "v2", "booked_at": "2026-12-11", "amount_cents": 4500,
     "raw_label": "VIR BOB", "currency": "EUR", "status": "booked"}]'
);
reset role;

select results_eq(
  $$select from_user, to_user, amount_cents, exists (
      select from public.settlement_transfers x where x.settlement_id = s.id)
    from public.settlements s where space_id = current_setting('test.home')::uuid$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid,
    '11111111-1111-1111-1111-111111111111'::uuid, 4500::bigint, true)$$,
  'a transfer of exactly what is owed settles it'
);
delete from public.account_visibilities;

select is_empty(
  $$select * from private.space_nets(current_setting('test.home')::uuid)$$,
  'Home is balanced'
);

-- ---------------------------------------------------------------------------
-- A part of a transaction, its categories, free and default shares
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select lives_ok(
  $$select public.share_expense(current_setting('test.resto')::uuid,
    current_setting('test.home')::uuid, -1001)$$,
  'Alice shares a part of her dinner'
);

select results_eq(
  $$select space_id = current_setting('test.home')::uuid, amount_cents
    from public.transaction_splits
    where transaction_id = current_setting('test.resto')::uuid
    order by amount_cents$$,
  $$values (false, -2000::bigint), (true, -1001::bigint)$$,
  'the transaction is split between her and Home'
);

select results_eq(
  $$select user_id, amount_cents from public.shared_expense_shares
    where transaction_id = current_setting('test.resto')::uuid order by user_id$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, -501::bigint),
           ('22222222-2222-2222-2222-222222222222'::uuid, -500::bigint)$$,
  'the cent left goes to the first member by id'
);

select lives_ok(
  $$select public.set_transaction_category(current_setting('test.resto')::uuid,
    (select id from public.categories
     where space_id = current_setting('test.a_space')::uuid
       and system_kind = 'uncategorized'), false)$$,
  'Alice recategorizes her part'
);

select results_eq(
  $$select count(*)::integer, sum(amount_cents)::bigint
    from public.transaction_splits
    where transaction_id = current_setting('test.resto')::uuid
      and space_id = current_setting('test.home')::uuid$$,
  $$values (1, -1001::bigint)$$,
  'the shared part stays as it was'
);

select throws_ok(
  $$select public.split_transaction(current_setting('test.resto')::uuid,
    jsonb_build_array(jsonb_build_object('category_id',
      (select id from public.categories
       where space_id = current_setting('test.a_space')::uuid
         and system_kind = 'uncategorized'), 'amount_cents', -3001)))$$,
  '22023', null,
  'her parts add up to her personal part only'
);

select lives_ok(
  $$select public.set_shared_expense_shares(current_setting('test.resto')::uuid,
    '[{"user_id": "11111111-1111-1111-1111-111111111111", "amount_cents": 0},
      {"user_id": "22222222-2222-2222-2222-222222222222", "amount_cents": -1001}]')$$,
  'the payer divides freely'
);

select results_eq(
  $$select from_user, to_user, amount_cents from public.space_settle_plan(
    current_setting('test.home')::uuid)$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid,
    '11111111-1111-1111-1111-111111111111'::uuid, 1001::bigint)$$,
  'Bob owes the whole part'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select lives_ok(
  $$select public.record_settlement(current_setting('test.home')::uuid,
    '22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111',
    1001, 'EUR')$$,
  'a member records a settlement by hand'
);

select is_empty(
  $$select * from public.space_balance(current_setting('test.home')::uuid)$$,
  'which settles the debt'
);

select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.delete_settlement(
    (select id from public.settlements limit 1))$$,
  '42501', null,
  'an outsider deletes no settlement'
);

-- ---------------------------------------------------------------------------
-- Default split, mode
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.set_expense_split(current_setting('test.home')::uuid,
    '{"11111111-1111-1111-1111-111111111111": 70,
      "22222222-2222-2222-2222-222222222222": 20}')$$,
  '22023', null,
  'a split adds up to 100 %'
);

select public.set_expense_split(current_setting('test.home')::uuid,
  '{"11111111-1111-1111-1111-111111111111": 70,
    "22222222-2222-2222-2222-222222222222": 30}');

select is(
  (select expense_split from public.spaces
   where id = current_setting('test.home')::uuid),
  null::jsonb,
  'the split waits for Bob''s agreement'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.respond_to_request(
  (select id from public.space_requests
   where space_id = current_setting('test.home')::uuid
     and kind = 'expense_split'),
  true);
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select public.share_expense(current_setting('test.hotel')::uuid,
  current_setting('test.home')::uuid);

select results_eq(
  $$select user_id, amount_cents from public.shared_expense_shares
    where transaction_id = current_setting('test.hotel')::uuid order by user_id$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, -6300::bigint),
           ('22222222-2222-2222-2222-222222222222'::uuid, -2700::bigint)$$,
  'once agreed, the default split applies'
);

reset role;
update public.spaces set shared_expense_mode = 'common_unbalanced'
where id = current_setting('test.home')::uuid;
set local role authenticated;

select public.share_expense(current_setting('test.cinema')::uuid,
  current_setting('test.home')::uuid);

select is(
  (select balanced from public.shared_expenses
   where transaction_id = current_setting('test.cinema')::uuid),
  false,
  'without balance, an expense creates no debt'
);

reset role;
update public.spaces set shared_expense_mode = 'ignore'
where id = current_setting('test.home')::uuid;
set local role authenticated;

select throws_ok(
  $$select public.share_expense(current_setting('test.musee')::uuid,
    current_setting('test.home')::uuid)$$,
  '22023', null,
  'a space that ignores shared expenses takes none'
);

-- ---------------------------------------------------------------------------
-- Three members: crossed debts are simplified
-- ---------------------------------------------------------------------------

reset role;
delete from public.shared_expenses
where transaction_id = current_setting('test.hotel')::uuid;
insert into public.shared_expenses
  (transaction_id, space_id, amount_cents, payer_id, balanced)
values
  (current_setting('test.hotel')::uuid, current_setting('test.trip')::uuid,
   -9000, '11111111-1111-1111-1111-111111111111', true),
  (current_setting('test.taxi')::uuid, current_setting('test.trip')::uuid,
   -3000, '22222222-2222-2222-2222-222222222222', true);
insert into public.shared_expense_shares (transaction_id, user_id, amount_cents)
select current_setting('test.hotel')::uuid, m.user_id, -3000
from public.space_members m where m.space_id = current_setting('test.trip')::uuid
union all
select current_setting('test.taxi')::uuid, m.user_id, -1000
from public.space_members m where m.space_id = current_setting('test.trip')::uuid;

select results_eq(
  $$select from_user, to_user, amount_cents
    from private.settle_plan(current_setting('test.trip')::uuid)$$,
  $$values ('55555555-5555-5555-5555-555555555555'::uuid,
      '11111111-1111-1111-1111-111111111111'::uuid, 4000::bigint),
    ('22222222-2222-2222-2222-222222222222'::uuid,
      '11111111-1111-1111-1111-111111111111'::uuid, 1000::bigint)$$,
  'two transfers settle what four debts owed'
);

-- ---------------------------------------------------------------------------
-- Taking back, leaving
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select public.unshare_expense(current_setting('test.courses')::uuid);

select results_eq(
  $$select space_id = current_setting('test.a_space')::uuid, amount_cents
    from public.transaction_splits
    where transaction_id = current_setting('test.courses')::uuid$$,
  $$values (true, -9000::bigint)$$,
  'taken back, the expense returns whole to Alice''s space'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is_empty(
  $$select 1 from public.transactions where id = current_setting('test.courses')::uuid$$,
  'and Bob no longer sees it'
);

select public.leave_space(current_setting('test.home')::uuid);

select is_empty(
  $$select 1 from public.transactions where id = current_setting('test.resto')::uuid$$,
  'after leaving, Bob no longer sees the expenses of the space'
);

reset role;

select is(
  (select count(*)::integer from public.shared_expenses
   where space_id = current_setting('test.home')::uuid),
  2,
  'the shared expenses stay in the space''s history'
);

select * from finish();
rollback;
