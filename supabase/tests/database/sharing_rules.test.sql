-- The rules between the members of a shared space: what links two
-- transactions, the categories of an account shown in full, undoing a
-- change, and the invitations of who left.
begin;

create extension if not exists pgtap with schema extensions;

select plan(25);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice shows Main and Card in full to Home, and hides Savings and
-- Other. Bob is a member of Home; Carol is nobody yet.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
   '{"full_name": "Alice"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob"}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com',
   '{"full_name": "Carol"}');

select set_config(
  'test.alice_space',
  (select id::text from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  true
);

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role, trust_all, joined_at)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner', false,
   now() - interval '2 days'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member', true,
   now() - interval '1 day');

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
   currency, balance_cents, is_card)
values
  ('a0000000-0000-0000-0000-000000000001',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main', 'EUR',
   100000, false),
  ('a0000000-0000-0000-0000-000000000002',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-2', 'savings', 'Savings',
   'EUR', 500000, false),
  ('a0000000-0000-0000-0000-000000000003',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-3', 'checking', 'Card',
   'EUR', 0, true),
  ('a0000000-0000-0000-0000-000000000004',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-4', 'checking', 'Other',
   'EUR', 20000, false);

insert into public.account_visibilities (account_id, space_id, level)
values
  ('a0000000-0000-0000-0000-000000000001',
   '50000000-0000-0000-0000-000000000001', 'full'),
  ('a0000000-0000-0000-0000-000000000003',
   '50000000-0000-0000-0000-000000000001', 'full');

-- A transfer from Main to Savings, bread paid from Main, a card purchase
-- that repeats a line of Other, and a lawyer paid from Other.
insert into public.transactions
  (id, account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
values
  ('b0000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000001', 'out', '2026-12-01', -20000,
   'EUR', 'VIR EPARGNE', 'booked'),
  ('b0000000-0000-0000-0000-000000000002',
   'a0000000-0000-0000-0000-000000000002', 'in', '2026-12-01', 20000,
   'EUR', 'VIR EPARGNE', 'booked'),
  ('b0000000-0000-0000-0000-000000000003',
   'a0000000-0000-0000-0000-000000000001', 'bread', '2026-12-02', -300,
   'EUR', 'BOULANGERIE', 'booked'),
  ('b0000000-0000-0000-0000-000000000004',
   'a0000000-0000-0000-0000-000000000004', 'shoes', '2026-12-03', -9000,
   'EUR', 'CB CHAUSSURES', 'booked'),
  ('b0000000-0000-0000-0000-000000000005',
   'a0000000-0000-0000-0000-000000000003', 'shoes', '2026-12-03', -9000,
   'EUR', 'CHAUSSURES', 'booked'),
  ('b0000000-0000-0000-0000-000000000006',
   'a0000000-0000-0000-0000-000000000004', 'lawyer', '2026-12-04', -50000,
   'EUR', 'CABINET MARTIN', 'booked');

update public.transactions
set transfer_pair_id = 'b0000000-0000-0000-0000-000000000002'
where id = 'b0000000-0000-0000-0000-000000000001';
update public.transactions
set transfer_pair_id = 'b0000000-0000-0000-0000-000000000001'
where id = 'b0000000-0000-0000-0000-000000000002';
update public.transactions
set mirror_of = 'b0000000-0000-0000-0000-000000000004'
where id = 'b0000000-0000-0000-0000-000000000005';

insert into public.categories (id, space_id, parent_id, name)
values
  ('c0000000-0000-0000-0000-000000000001',
   current_setting('test.alice_space')::uuid, null, 'Food shops'),
  ('c0000000-0000-0000-0000-000000000002',
   current_setting('test.alice_space')::uuid,
   'c0000000-0000-0000-0000-000000000001', 'Bakery'),
  ('c0000000-0000-0000-0000-000000000003',
   current_setting('test.alice_space')::uuid, null, 'Lawyer'),
  ('c0000000-0000-0000-0000-000000000004',
   current_setting('test.alice_space')::uuid, null, 'Shoes');

delete from public.transaction_splits
where transaction_id::text like 'b0000000-%';
insert into public.transaction_splits
  (transaction_id, category_id, amount_cents, space_id, source)
select x.transaction_id::uuid,
  coalesce(x.category_id::uuid, (
    select c.id from public.categories c
    where c.space_id = current_setting('test.alice_space')::uuid
      and c.system_kind = 'transfer')),
  x.amount_cents, current_setting('test.alice_space')::uuid, 'auto'
from (values
  ('b0000000-0000-0000-0000-000000000001', null, -20000),
  ('b0000000-0000-0000-0000-000000000002', null, 20000),
  ('b0000000-0000-0000-0000-000000000003',
   'c0000000-0000-0000-0000-000000000002', -300),
  ('b0000000-0000-0000-0000-000000000004',
   'c0000000-0000-0000-0000-000000000004', -9000),
  ('b0000000-0000-0000-0000-000000000005',
   'c0000000-0000-0000-0000-000000000004', -9000),
  ('b0000000-0000-0000-0000-000000000006',
   'c0000000-0000-0000-0000-000000000003', -50000)
) as x (transaction_id, category_id, amount_cents);

select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');

-- Runs a statement as a user of the app.
create function pg_temp.as_user(p_name text, p_sql text)
returns void
language plpgsql
as $$
declare
  user_id uuid := (select u.id from auth.users u
                   where u.email = p_name || '@example.com');
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', user_id, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  reset role;
end;
$$;

-- Becomes a user of the app, for the statements that follow.
create function pg_temp.become(p_name text)
returns void
language sql
security definer
as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', u.id, 'role', 'authenticated')::text, true)
  from auth.users u where u.email = p_name || '@example.com';
$$;

-- The budget of the whole month of Home.
create function pg_temp.budget()
returns bigint
language sql
as $$
  select v.amount_cents
  from public.budgets b
  join public.budget_versions v on v.budget_id = b.id
  where b.space_id = '50000000-0000-0000-0000-000000000001'
    and b.category_id is null
  order by v.valid_from desc, v.created_at desc
  limit 1;
$$;

-- ---------------------------------------------------------------------------
-- What links two transactions
-- ---------------------------------------------------------------------------

select pg_temp.become('bob');
set local role authenticated;

select throws_ok(
  $$select transfer_pair_id from public.transactions$$,
  '42501', null,
  'nobody reads the pair of a transaction in the table'
);
select throws_ok(
  $$select mirror_of from public.transactions$$,
  '42501', null,
  'nor the line a card line repeats'
);
select results_eq(
  $$select id, transfer_pair_id from public.v_transactions order by id$$,
  $$values
    ('b0000000-0000-0000-0000-000000000001'::uuid,
     'b0000000-0000-0000-0000-000000000001'::uuid),
    ('b0000000-0000-0000-0000-000000000003', null)$$,
  'a transfer to a hidden account stays a transfer, paired with itself'
);
reset role;
update public.transaction_splits
set category_id = 'c0000000-0000-0000-0000-000000000002'
where transaction_id = 'b0000000-0000-0000-0000-000000000001';
set local role authenticated;
select is(
  (select transfer_pair_id from public.v_transactions
   where id = 'b0000000-0000-0000-0000-000000000001'),
  null,
  'and with nothing once its category no longer tells a transfer'
);
reset role;
update public.transaction_splits
set category_id = (
  select c.id from public.categories c
  where c.space_id = current_setting('test.alice_space')::uuid
    and c.system_kind = 'transfer')
where transaction_id = 'b0000000-0000-0000-0000-000000000001';
set local role authenticated;
select results_eq(
  $$select id from public.transactions order by id$$,
  $$values ('b0000000-0000-0000-0000-000000000001'::uuid),
    ('b0000000-0000-0000-0000-000000000003')$$,
  'a card line that repeats a line of a hidden account is not shown either'
);
select is_empty(
  $$select 1 from public.transaction_splits
    where transaction_id = 'b0000000-0000-0000-0000-000000000005'$$,
  'nor its parts'
);
select is(
  public.visible_transfer_pair('b0000000-0000-0000-0000-000000000001'),
  null,
  'asking for the pair says nothing more'
);

-- ---------------------------------------------------------------------------
-- The categories of an account shown in full
-- ---------------------------------------------------------------------------

select results_eq(
  $$select coalesce(name, system_kind::text) from public.categories
    where space_id = current_setting('test.alice_space')::uuid
    order by 1$$,
  $$values ('Bakery'), ('Food shops'), ('transfer')$$,
  'the others read the categories of what they see, and their parents'
);

select pg_temp.become('alice');

select results_eq(
  $$select id, transfer_pair_id from public.v_transactions
    where transfer_pair_id is not null order by id$$,
  $$values
    ('b0000000-0000-0000-0000-000000000001'::uuid,
     'b0000000-0000-0000-0000-000000000002'::uuid),
    ('b0000000-0000-0000-0000-000000000002',
     'b0000000-0000-0000-0000-000000000001')$$,
  'who reads both legs reads the pair'
);
select results_eq(
  $$select id from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000003'$$,
  $$values ('b0000000-0000-0000-0000-000000000005'::uuid)$$,
  'the members of the account''s space read the card line'
);
select is_empty(
  $$select 1 from public.v_transactions
    where id = 'b0000000-0000-0000-0000-000000000005'$$,
  'which the list still leaves out'
);
select results_eq(
  $$select flow::text from public.v_budget_flows
    where transaction_id = 'b0000000-0000-0000-0000-000000000001'$$,
  $$values ('savings')$$,
  'a transfer to their savings still counts as savings'
);
select lives_ok(
  $$select * from public.recurring_series(
    current_setting('test.alice_space')::uuid)$$,
  'the recurring series are still read'
);
select ok(
  (select count(*) > 4 from public.categories
   where space_id = current_setting('test.alice_space')::uuid),
  'the members of a space read all its categories'
);

reset role;

-- ---------------------------------------------------------------------------
-- Undoing a change
-- ---------------------------------------------------------------------------

select pg_temp.as_user('alice', $$select public.set_budget(
  '50000000-0000-0000-0000-000000000001', null, 10000)$$);
select set_config('test.first',
  (select id::text from public.space_requests), true);
select throws_ok(
  $$select pg_temp.as_user('alice', format(
    'select public.revert_request(%L)', current_setting('test.first')))$$,
  '42501', null,
  'the author of a change does not undo it alone'
);

select pg_temp.as_user('alice', $$select public.set_budget(
  '50000000-0000-0000-0000-000000000001', null, 20000)$$);
select set_config('test.second',
  (select id::text from public.space_requests
   where id::text <> current_setting('test.first')), true);
select throws_ok(
  $$select pg_temp.as_user('bob', format(
    'select public.revert_request(%L)', current_setting('test.first')))$$,
  '55000', null,
  'a change that another one replaced is not undone'
);
select is(pg_temp.budget(), 20000::bigint, 'and nothing moved');

delete from public.notifications;
select pg_temp.as_user('bob', format(
  'select public.revert_request(%L)', current_setting('test.second')));
select is(pg_temp.budget(), 10000::bigint,
  'the member a change did without undoes the last one');
select results_eq(
  $$select u.email::text, n.kind::text, n.payload ->> 'author_name'
    from public.notifications n
    join auth.users u on u.id = n.user_id$$,
  $$values ('alice@example.com', 'change_applied', 'Bob')$$,
  'and the others are told'
);
select lives_ok(
  $$select pg_temp.as_user('bob', format(
    'select public.revert_request(%L)', current_setting('test.first')))$$,
  'then the one before, the last one again'
);

select pg_temp.as_user('bob', $$select public.set_trust_all(
  '50000000-0000-0000-0000-000000000001', false)$$);
select pg_temp.as_user('alice', $$select public.set_budget(
  '50000000-0000-0000-0000-000000000001', null, 30000)$$);
select pg_temp.as_user('bob', format(
  'select public.respond_to_request(%L, true)', r.id))
from public.space_requests r where r.status = 'pending';
select throws_ok(
  $$select pg_temp.as_user('bob', format(
    'select public.revert_request(%L)', r.id))
    from public.space_requests r where r.status = 'applied'$$,
  '42501', null,
  'who accepted a change does not undo it alone'
);

-- ---------------------------------------------------------------------------
-- Invitations
-- ---------------------------------------------------------------------------

select pg_temp.become('alice');
set local role authenticated;
select set_config('test.token_alice', public.create_space_invitation(
  '50000000-0000-0000-0000-000000000001'), true);
select pg_temp.become('bob');
select set_config('test.token_bob', public.create_space_invitation(
  '50000000-0000-0000-0000-000000000001'), true);
select public.leave_space('50000000-0000-0000-0000-000000000001');

select throws_ok(
  $$select public.accept_space_invitation(
    current_setting('test.token_alice'))$$,
  'P0002', null,
  'who left does not come back with an invitation made before'
);
reset role;
select is_empty(
  $$select 1 from public.space_invitations$$,
  'leaving ends every invitation of the space'
);

-- An invitation that outlived its author, however it did.
insert into public.space_invitations (token, space_id, created_by)
values ('left-behind', '50000000-0000-0000-0000-000000000001',
  '22222222-2222-2222-2222-222222222222');
select pg_temp.become('carol');
set local role authenticated;
select throws_ok(
  $$select public.accept_space_invitation('left-behind')$$,
  'P0002', null,
  'an invitation is worth nothing once its author is no longer a member'
);

select pg_temp.become('alice');
select set_config('test.token_alice', public.create_space_invitation(
  '50000000-0000-0000-0000-000000000001'), true);
select pg_temp.become('carol');
select is(
  public.accept_space_invitation(current_setting('test.token_alice')),
  '50000000-0000-0000-0000-000000000001'::uuid,
  'the invitation of a member still lets in'
);
reset role;

select * from finish();
rollback;
