-- Expenses shared and repayments noted offline, sent late: once per id, a word
-- per outcome, never the same payment twice.
begin;

create extension if not exists pgtap with schema extensions;

select plan(68);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice, Bob and Dan share "Home", Alice alone has "Trip"; Carol is
-- outside, with a group of her own. Alice and Bob each have a bank account.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('33333333-3333-3333-3333-333333333333', 'dan@example.com', '{}'),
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
  '[{"fingerprint": "f1", "booked_at": "2026-12-01", "amount_cents": -9000,
     "raw_label": "COURSES", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f2", "booked_at": "2026-12-02", "amount_cents": -3000,
     "raw_label": "RESTO", "currency": "EUR", "status": "booked"},
    {"fingerprint": "f3", "booked_at": "2026-12-03", "amount_cents": -100,
     "raw_label": "ATTENTE", "currency": "EUR", "status": "pending"}]'
);
select public.bank_ingest_transactions(
  'b0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "t1", "booked_at": "2026-12-03", "amount_cents": -3000,
     "raw_label": "TAXI", "currency": "EUR", "status": "booked"}]'
);
reset role;

select set_config('test.' || lower(raw_label), id::text, true)
from public.transactions;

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

-- The group and the amount of a shared expense, and the parts of its members.
create function pg_temp.sharing(p_transaction text)
returns text
language sql
security definer
set search_path = ''
as $$
  select coalesce((
    select s.name || ' ' || e.amount_cents || ': ' || (
      select string_agg(left(x.user_id::text, 1) || ' ' || x.amount_cents,
        ', ' order by x.user_id)
      from public.shared_expense_shares x
      where x.transaction_id = e.transaction_id and x.amount_cents <> 0)
    from public.shared_expenses e
    join public.spaces s on s.id = e.space_id
    where e.transaction_id = p_transaction::uuid
  ), 'not shared');
$$;

-- The categories of a transaction in a space.
create function pg_temp.sorted(p_transaction text, p_space text)
returns text
language sql
security definer
set search_path = ''
as $$
  select string_agg(c.name_key || ' ' || s.amount_cents, ', '
    order by c.name_key)
  from public.transaction_splits s
  join public.categories c on c.id = s.category_id
  where s.transaction_id = p_transaction::uuid
    and s.space_id = p_space::uuid;
$$;

create function pg_temp.category(p_space text, p_key text)
returns uuid
language sql
security definer
set search_path = ''
as $$
  select id from public.categories
  where space_id = p_space::uuid and name_key = p_key;
$$;

-- The repayments of a group: who, to whom, how much.
create function pg_temp.settled(p_space text)
returns text
language sql
security definer
set search_path = ''
as $$
  select coalesce(string_agg(
    left(from_user::text, 1) || ' to ' || left(to_user::text, 1) || ' '
      || amount_cents || ' ' || currency,
    ', ' order by from_user, to_user, currency, amount_cents), '')
  from public.settlements where space_id = p_space::uuid;
$$;

create function pg_temp.settlements(p_space text)
returns uuid[]
language sql
security definer
set search_path = ''
as $$
  select coalesce(array_agg(id), '{}')
  from public.settlements where space_id = p_space::uuid;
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

-- A state of sharing: a group, an amount and the parts of A(lice) and B(ob).
create function pg_temp.with(
  p_space text, p_cents bigint, p_a bigint default null, p_b bigint default null
)
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'space_id', p_space, 'amount_cents', p_cents, 'currency', 'EUR',
    'shares', case when p_a is null then null else jsonb_build_array(
      jsonb_build_object('user_id', '11111111-1111-1111-1111-111111111111',
        'amount_cents', p_a),
      jsonb_build_object('user_id', '22222222-2222-2222-2222-222222222222',
        'amount_cents', p_b)) end);
$$;

-- A change of Alice about one of her expenses.
create function pg_temp.share(
  p_operation text, p_transaction text, p_sharing jsonb,
  p_seen jsonb default null
)
returns text
language sql
as $$
  select public.share_expense_once(
    ('5a000000-0000-0000-0000-0000000000' || p_operation)::uuid,
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.' || p_transaction)::uuid, p_sharing, p_seen);
$$;

-- A repayment of Bob to Alice, noted by whoever asks.
create function pg_temp.settle(
  p_operation text, p_space text, p_cents bigint, p_seen uuid[] default null,
  p_currency text default 'EUR'
)
returns text
language sql
as $$
  select public.record_settlement_once(
    ('5e000000-0000-0000-0000-0000000000' || p_operation)::uuid,
    (select auth.uid()), current_setting('test.' || p_space)::uuid,
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111', p_cents, p_currency, p_seen);
$$;

set local role authenticated;
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select set_config('test.home', public.create_shared_space('Home')::text, true);
select set_config('test.trip', public.create_shared_space('Trip')::text, true);
select pg_temp.i_am('44444444-4444-4444-4444-444444444444');
select set_config('test.secret', public.create_shared_space('Secret')::text, true);
reset role;
insert into public.space_members (space_id, user_id)
values
  (current_setting('test.home')::uuid, '22222222-2222-2222-2222-222222222222'),
  (current_setting('test.home')::uuid, '33333333-3333-3333-3333-333333333333');
-- Dan pays nothing by default.
update public.spaces
set expense_split = '{"11111111-1111-1111-1111-111111111111": 50,
  "22222222-2222-2222-2222-222222222222": 50}'
where id = current_setting('test.home')::uuid;

-- ---------------------------------------------------------------------------
-- Who may ask
-- ---------------------------------------------------------------------------

select ok(
  not has_function_privilege('anon',
    'public.share_expense_once(uuid, uuid, uuid, jsonb, jsonb)', 'execute')
  and not has_function_privilege('anon',
    'public.record_settlement_once(uuid, uuid, uuid, uuid, uuid, bigint, text, uuid[])',
    'execute'),
  'anon sends no late expense nor repayment'
);
select ok(
  not has_function_privilege('authenticated',
    'private.share_once(uuid, jsonb, jsonb)', 'execute')
  and not has_function_privilege('authenticated',
    'private.settle_once(uuid, uuid, uuid, bigint, text, uuid[])', 'execute')
  and not has_function_privilege('authenticated',
    'private.current_sharing(uuid)', 'execute'),
  'the app only calls the functions that claim an id'
);

set local role authenticated;
select pg_temp.i_am(null);
select throws_ok(
  $$select pg_temp.share('01', 'courses', '{}')$$,
  '42501', 'not signed in', 'a call without a user is an error, not a word'
);
select throws_ok(
  $$select pg_temp.settle('01', 'home', 100)$$,
  '42501', 'not signed in', 'for a repayment too'
);

-- ---------------------------------------------------------------------------
-- Sharing
-- ---------------------------------------------------------------------------

select pg_temp.i_am('11111111-1111-1111-1111-111111111111');

select is(
  pg_temp.share('01', 'courses',
    pg_temp.with(current_setting('test.home'), -9000), '{}'),
  'applied', 'share: an expense that was not shared is shared'
);
select is(
  pg_temp.sharing(current_setting('test.courses')),
  'Home -9000: 1 -4500, 2 -4500', 'with the default split of the group'
);
select is(
  pg_temp.stored('5a000000-0000-0000-0000-000000000001'), 'share applied',
  'the word is stored under the id'
);
select is(
  pg_temp.share('02', 'courses',
    pg_temp.with(current_setting('test.home'), -9000), '{}'),
  'applied', 'share: a new id for a sharing already there is applied'
);

select public.unshare_expense(current_setting('test.courses')::uuid);
select is(
  pg_temp.share('01', 'courses',
    pg_temp.with(current_setting('test.home'), -9000), '{}'),
  'applied', 'share: the same id again answers the same word'
);
select is(
  pg_temp.sharing(current_setting('test.courses')), 'not shared',
  'and does nothing: what was undone since stays undone'
);
select throws_ok(
  $$select public.record_settlement_once(
    '5a000000-0000-0000-0000-000000000001',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.home')::uuid,
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111', 1, 'EUR')$$,
  '22023', null, 'an id belongs to one kind of change'
);

-- Shared meanwhile from another phone, otherwise.
select public.share_expense(
  current_setting('test.courses')::uuid, current_setting('test.trip')::uuid);
select is(
  pg_temp.share('03', 'courses',
    pg_temp.with(current_setting('test.home'), -9000), '{}'),
  'kept', 'share: an expense already shared elsewhere stays there'
);
select is(
  pg_temp.sharing(current_setting('test.courses')), 'Trip -9000: 1 -9000',
  'nothing is written'
);
select is(
  pg_temp.share('04', 'courses',
    pg_temp.with(current_setting('test.home'), -6000)),
  'applied', 'share: without what was seen, the change is forced'
);
select is(
  pg_temp.sharing(current_setting('test.courses')),
  'Home -6000: 1 -3000, 2 -3000', 'the expense changes group'
);

-- ---------------------------------------------------------------------------
-- Dividing it again
-- ---------------------------------------------------------------------------

select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select public.set_shared_expense_category(
  current_setting('test.courses')::uuid,
  pg_temp.category(current_setting('test.home'), 'gifts'));
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');

select is(
  pg_temp.share('05', 'courses',
    pg_temp.with(current_setting('test.home'), -6000, -1000, -5000),
    pg_temp.with(current_setting('test.home'), -6000, -3000, -3000)),
  'applied', 'share: an expense is divided again'
);
select is(
  pg_temp.sharing(current_setting('test.courses')),
  'Home -6000: 1 -1000, 2 -5000', 'as the user wanted'
);
select is(
  pg_temp.sorted(current_setting('test.courses'), current_setting('test.home')),
  'gifts -6000', 'the category another member gave it stays'
);
select is(
  pg_temp.share('06', 'courses',
    pg_temp.with(current_setting('test.home'), -6000, -2000, -4000),
    pg_temp.with(current_setting('test.home'), -6000, -3000, -3000)),
  'kept', 'share: parts changed meanwhile stay'
);
select is(
  pg_temp.share('07', 'courses',
    pg_temp.with(current_setting('test.home'), -6000, 0, -6000),
    pg_temp.with(current_setting('test.home'), -6000)),
  'applied', 'share: parts the phone did not show are not compared'
);
select is(
  pg_temp.share('08', 'courses',
    pg_temp.with(current_setting('test.home'), -8000),
    pg_temp.with(current_setting('test.home'), -6000)),
  'applied', 'share: another amount of the same expense'
);
select ok(
  pg_temp.sharing(current_setting('test.courses'))
    = 'Home -8000: 1 -4000, 2 -4000'
  and pg_temp.sorted(current_setting('test.courses'),
    current_setting('test.home')) = 'gifts -8000',
  'is shared again, in the category of the group'
);
select is(
  pg_temp.share('09', 'courses',
    pg_temp.with(current_setting('test.home'), -8000, -1000, -1000)),
  'refused', 'share: parts that do not add up are refused'
);
select is(
  pg_temp.share('10', 'courses',
    pg_temp.with(current_setting('test.home'), -9999)),
  'refused', 'share: so is more than the expense'
);
select is(
  pg_temp.share('11', 'courses',
    pg_temp.with(current_setting('test.home'), -5000) || '{"currency": "USD"}'),
  'refused', 'share: and an amount in another currency'
);
select is(
  pg_temp.sharing(current_setting('test.courses')),
  'Home -8000: 1 -4000, 2 -4000', 'a refusal leaves the expense as it was'
);

-- ---------------------------------------------------------------------------
-- Stopping
-- ---------------------------------------------------------------------------

select is(
  pg_temp.share('12', 'courses', '{}',
    pg_temp.with(current_setting('test.trip'), -9000)),
  'kept', 'stop: an expense shared otherwise meanwhile stays shared'
);
select is(
  pg_temp.share('13', 'courses', '{}',
    pg_temp.with(current_setting('test.home'), -8000, -4000, -4000)),
  'applied', 'stop: an expense is no longer shared'
);
select is(
  pg_temp.sharing(current_setting('test.courses')), 'not shared', 'it is not'
);
select is(
  pg_temp.share('14', 'courses', '{}',
    pg_temp.with(current_setting('test.home'), -8000, -4000, -4000)),
  'applied', 'stop: already done elsewhere, nothing more to do'
);

-- ---------------------------------------------------------------------------
-- What is out of reach
-- ---------------------------------------------------------------------------

select is(
  pg_temp.share('20', 'taxi',
    pg_temp.with(current_setting('test.home'), -3000), '{}'),
  'gone_transaction', 'share: the expense of another is not there'
);
select is(
  public.share_expense_once(
    '5a000000-0000-0000-0000-000000000021',
    '11111111-1111-1111-1111-111111111111', gen_random_uuid(),
    pg_temp.with(current_setting('test.home'), -3000), '{}'),
  'gone_transaction', 'share: a transaction that does not exist says the same'
);
select is(
  pg_temp.share('22', 'attente',
    pg_temp.with(current_setting('test.home'), -100), '{}'),
  'refused', 'share: a transaction the bank has not booked is refused'
);
select is(
  pg_temp.share('23', 'resto',
    pg_temp.with(current_setting('test.secret'), -3000), '{}'),
  'gone_space', 'share: the group of others is not there'
);
select is(
  pg_temp.share('24', 'resto',
    pg_temp.with(gen_random_uuid()::text, -3000), '{}'),
  'gone_space', 'share: a group that does not exist says the same'
);
select is(
  pg_temp.share('25', 'resto',
    pg_temp.with(current_setting('test.trip'), -3000, -1500, -1500), '{}'),
  'gone_member', 'share: a part for who is not in the group'
);
select is(
  public.share_expense_once(
    '5a000000-0000-0000-0000-000000000026',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.resto')::uuid,
    pg_temp.with(current_setting('test.home'), -3000), '{}'),
  'not_yours', 'share: a change kept by another user is not sent'
);
select ok(
  pg_temp.sharing(current_setting('test.resto')) = 'not shared'
  and pg_temp.stored('5a000000-0000-0000-0000-000000000026') = '',
  'nothing is written, nothing is stored'
);

reset role;
update public.spaces set shared_expense_mode = 'ignore'
where id = current_setting('test.trip')::uuid;
set local role authenticated;
select is(
  pg_temp.share('27', 'resto',
    pg_temp.with(current_setting('test.trip'), -3000), '{}'),
  'refused', 'share: a group that ignores shared expenses now refuses'
);
select public.share_expense(
  current_setting('test.resto')::uuid, current_setting('test.home')::uuid);
select is(
  pg_temp.share('28', 'resto',
    pg_temp.with(current_setting('test.trip'), -3000)),
  'refused', 'share: even forced from another group'
);
select is(
  pg_temp.sharing(current_setting('test.resto')),
  'Home -3000: 1 -1500, 2 -1500', 'which keeps the expense'
);

-- ---------------------------------------------------------------------------
-- Repayments
-- ---------------------------------------------------------------------------

select is(
  pg_temp.settle('01', 'home', 1500), 'applied',
  'settle: a repayment is recorded'
);
select is(
  pg_temp.settled(current_setting('test.home')), '2 to 1 1500 EUR', 'as noted'
);
select is(
  pg_temp.stored('5e000000-0000-0000-0000-000000000001'), 'settle applied',
  'the word is stored under the id'
);
select is(
  pg_temp.settle('01', 'home', 1500), 'applied',
  'settle: the same id again answers the same word'
);
select is(
  pg_temp.settle('02', 'home', 1500), 'applied',
  'settle: the caller noted it already, an answer got lost'
);
select is(
  pg_temp.settled(current_setting('test.home')), '2 to 1 1500 EUR',
  'it counts once'
);

-- Bob notes, without a connection, what Alice noted online.
select pg_temp.i_am('22222222-2222-2222-2222-222222222222');
select is(
  pg_temp.settle('03', 'home', 1500), 'kept',
  'settle: a repayment noted by the other member meanwhile stays alone'
);
select is(
  pg_temp.settle('04', 'home', 1000), 'kept',
  'settle: whatever its amount'
);
select is(
  pg_temp.settled(current_setting('test.home')), '2 to 1 1500 EUR',
  'it still counts once'
);
select is(
  pg_temp.settle('05', 'home', 1500, array[gen_random_uuid()]), 'kept',
  'settle: a repayment seen and deleted since says nothing of the others'
);
select set_config('test.seen',
  pg_temp.settlements(current_setting('test.home'))::text, true);
select is(
  pg_temp.settle('06', 'home', 1000, current_setting('test.seen')::uuid[]),
  'applied', 'settle: once seen, it does not stop a second one'
);
select is(
  pg_temp.settle('07', 'home', 1000, current_setting('test.seen')::uuid[]),
  'applied', 'settle: sent again after a lost answer'
);
select is(
  pg_temp.settled(current_setting('test.home')),
  '2 to 1 1000 EUR, 2 to 1 1500 EUR', 'the second one counts once'
);
select is(
  public.record_settlement_once(
    '5e000000-0000-0000-0000-000000000008',
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.home')::uuid,
    '11111111-1111-1111-1111-111111111111',
    '22222222-2222-2222-2222-222222222222', 700, 'EUR'),
  'applied', 'settle: a repayment the other way is another payment'
);
select is(
  pg_temp.settle('09', 'home', 500, null, 'USD'), 'applied',
  'settle: and so is one in another currency'
);

-- A transfer the server recognised: nobody noted it.
reset role;
delete from public.settlements;
with recognised as (
  insert into public.settlements
    (space_id, from_user, to_user, amount_cents, currency)
  values (current_setting('test.home')::uuid,
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111', 1500, 'EUR')
  returning id
)
insert into public.settlement_transfers (settlement_id, transaction_id)
select id, current_setting('test.taxi')::uuid from recognised;
set local role authenticated;
select is(
  pg_temp.settle('10', 'home', 1500), 'kept',
  'settle: a repayment recognised from a transfer meanwhile stays alone'
);
select is(
  pg_temp.settled(current_setting('test.home')), '2 to 1 1500 EUR',
  'the payment counts once'
);

-- What cannot be recorded.
select is(
  pg_temp.settle('11', 'home', 0, pg_temp.settlements(current_setting('test.home'))),
  'refused', 'settle: an amount of nothing is refused'
);
select is(
  pg_temp.settle('12', 'home', 5, null, 'euro'), 'refused',
  'settle: so is what is no currency'
);
select is(
  pg_temp.settle('13', 'secret', 100), 'gone_space',
  'settle: the group of others is not there'
);
select set_config('test.nowhere', gen_random_uuid()::text, true);
select is(
  pg_temp.settle('14', 'nowhere', 100), 'gone_space',
  'settle: a group that does not exist says the same'
);
select is(
  public.record_settlement_once(
    '5e000000-0000-0000-0000-000000000015',
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.home')::uuid,
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111', 100, 'EUR'),
  'not_yours', 'settle: a change kept by another user is not sent'
);
select is(
  pg_temp.stored('5e000000-0000-0000-0000-000000000015'), '',
  'nothing is stored'
);

-- ---------------------------------------------------------------------------
-- Bob leaves the group
-- ---------------------------------------------------------------------------

select public.leave_space(current_setting('test.home')::uuid);
select is(
  pg_temp.settle('20', 'home', 100), 'gone_space',
  'settle: who left the group no longer finds it'
);
select pg_temp.i_am('11111111-1111-1111-1111-111111111111');
select is(
  pg_temp.settle('21', 'home', 100), 'gone_member',
  'settle: who stays is told that the other one left'
);
select is(
  pg_temp.share('30', 'courses',
    pg_temp.with(current_setting('test.home'), -9000, -4500, -4500), '{}'),
  'gone_member', 'share: a part for who left the group'
);
select is(
  pg_temp.sharing(current_setting('test.courses')), 'not shared',
  'the expense stays with its owner'
);

select * from finish();
rollback;
