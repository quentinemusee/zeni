-- Budget alerts: thresholds, months, and what each member sees (milestone 8).
begin;

create extension if not exists pgtap with schema extensions;

select plan(32);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home", whose current account Alice's bank
-- feeds; Carol is outside. Each budget is one of 100 € for the whole month.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.m',
  date_trunc('month', current_date::timestamp)::date::text, true);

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
   consent_expires_at, last_synced_at)
values (
  '33333333-3333-3333-3333-333333333333',
  '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank', 'FR',
  now() + interval '180 days', now()
);

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency)
values
  ('a0000000-0000-0000-0000-000000000001',
   current_setting('test.a_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main', 'EUR'),
  ('a0000000-0000-0000-0000-000000000002',
   '50000000-0000-0000-0000-000000000001',
   '33333333-3333-3333-3333-333333333333', 'ref-2', 'checking', 'Joint',
   'EUR');

insert into public.budgets (id, space_id, category_id, currency)
values
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.a_space')::uuid, null, 'EUR'),
  ('b0000000-0000-0000-0000-000000000002',
   '50000000-0000-0000-0000-000000000001', null, 'EUR');
insert into public.budget_versions
  (budget_id, valid_from, amount_cents, rollover)
values
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.m')::date, 10000, false),
  ('b0000000-0000-0000-0000-000000000002',
   current_setting('test.m')::date, 10000, false);

-- A purchase of groceries (or its refund) brought by a sync, then the
-- evaluation of the connection.
create function pg_temp.spend(
  p_account text,
  p_ref text,
  p_amount bigint,
  p_booked_at date default current_date
)
returns void
language plpgsql
as $$
begin
  perform public.bank_ingest_transactions(
    p_account::uuid, null,
    jsonb_build_array(jsonb_build_object(
      'fingerprint', p_ref, 'booked_at', p_booked_at,
      'amount_cents', p_amount, 'currency', 'EUR',
      'raw_label', p_ref, 'status', 'booked'))
  );
  update public.transaction_splits s
  set category_id = c.id
  from public.transactions t, public.categories c
  where t.id = s.transaction_id and t.raw_label = p_ref
    and c.space_id = s.space_id and c.name_key = 'groceries';
  perform public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
end;
$$;

-- The alerts written since the last call: who, budget, percent, spent.
create function pg_temp.alerts()
returns table (who text, budget text, percent integer, spent integer)
language sql
as $$
  with told as (
    delete from public.notifications n
    where n.kind = 'budget_threshold'
    returning n.*
  )
  select split_part(u.email, '@', 1), right(t.payload ->> 'budget_id', 1),
    (t.payload ->> 'percent')::integer, (t.payload ->> 'spent_cents')::integer
  from told t
  join auth.users u on u.id = t.user_id
  order by 1, 2, 3;
$$;

-- ---------------------------------------------------------------------------
-- Thresholds and months
-- ---------------------------------------------------------------------------

select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T1', -7999);
select is_empty(
  $$select * from pg_temp.alerts()$$, 'below 80 %, nobody is told'
);

select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T2', -1);
select results_eq(
  $$select n.user_id, n.space_id, n.kind, n.payload
    from public.notifications n$$,
  $$select '11111111-1111-1111-1111-111111111111'::uuid,
      current_setting('test.a_space')::uuid,
      'budget_threshold'::public.notification_kind,
      jsonb_build_object(
        'budget_id', 'b0000000-0000-0000-0000-000000000001',
        'category_id', null, 'percent', 80, 'spent_cents', 8000,
        'budgeted_cents', 10000, 'currency', 'EUR',
        'month', current_setting('test.m'))$$,
  'at 80 %, Alice is told'
);
select isnt_empty(
  $$select * from pg_temp.alerts()$$, 'one alert is waiting for her'
);

select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T3', -1000);
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'R1', 5000);
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T4', -4500);
select is_empty(
  $$select * from pg_temp.alerts()$$,
  'a threshold is told once, even reached again after a refund'
);

select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T5', -1500);
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('alice', '1', 100, 10000)$$,
  'at 100 %, she is told again'
);

insert into public.alert_thresholds (user_id, budget_id, percents)
values ('11111111-1111-1111-1111-111111111111',
  'b0000000-0000-0000-0000-000000000001', '{90,150}');
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T6', -100);
select is_empty(
  $$select * from pg_temp.alerts()$$,
  'a threshold added below what was told is not told'
);
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'T7', -5000);
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('alice', '1', 150, 15100)$$,
  'a budget can have thresholds of its own'
);

update private.alert_events
set month = (month - interval '1 month')::date;
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('alice', '1', 150, 15100)$$,
  'every month starts again; of several thresholds the highest is told'
);
select results_eq(
  $$select percent from private.alert_events
    where month = current_setting('test.m')::date order by percent$$,
  $$values (90), (150)$$,
  'the others are told with it, once and for all'
);

-- ---------------------------------------------------------------------------
-- Common budgets
-- ---------------------------------------------------------------------------

select pg_temp.spend('a0000000-0000-0000-0000-000000000002', 'C1', -8500);
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('alice', '2', 80, 8500), ('bob', '2', 80, 8500)$$,
  'every member of the space is told about a common account, nobody else'
);

update public.alert_thresholds set percents = '{95}'
where user_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.spend('a0000000-0000-0000-0000-000000000002', 'C2', -1000);
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('bob', '2', 95, 9500)$$,
  'a budget without thresholds follows the template, live'
);

insert into public.space_alert_mutes (user_id, space_id)
values ('11111111-1111-1111-1111-111111111111',
  '50000000-0000-0000-0000-000000000001');
update public.alert_thresholds set percents = '{95,100}'
where user_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.spend('a0000000-0000-0000-0000-000000000002', 'C3', -1000);
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('bob', '2', 100, 10500)$$,
  'a member who muted the space is not told'
);

delete from public.space_alert_mutes;
delete from private.alert_events;
delete from public.alert_thresholds
where user_id = '11111111-1111-1111-1111-111111111111'
  and budget_id is not null;
update public.notification_settings set budget_alerts = false
where user_id = '22222222-2222-2222-2222-222222222222';
insert into public.alert_thresholds (user_id, budget_id, percents)
values ('11111111-1111-1111-1111-111111111111',
  'b0000000-0000-0000-0000-000000000001', '{}');
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select results_eq(
  $$select * from pg_temp.alerts()$$,
  $$values ('alice', '2', 100, 10500)$$,
  'neither is one who turned the alerts off, nor for a budget without any'
);
update public.notification_settings set budget_alerts = true;

-- ---------------------------------------------------------------------------
-- What is available
-- ---------------------------------------------------------------------------

delete from private.alert_events;
delete from public.alert_thresholds where budget_id is not null;
update public.alert_thresholds set percents = '{80,100}';
insert into public.budget_versions
  (budget_id, valid_from, amount_cents, rollover)
values ('b0000000-0000-0000-0000-000000000002',
  (current_setting('test.m')::date - interval '1 month')::date, 2500, true);
update public.budget_versions set rollover = true
where budget_id = 'b0000000-0000-0000-0000-000000000002';
insert into public.budget_versions
  (budget_id, valid_from, amount_cents, rollover)
values ('b0000000-0000-0000-0000-000000000001',
  (current_setting('test.m')::date - interval '1 month')::date, 10000, true);
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'LAST MONTH',
  -25000, current_setting('test.m')::date - 1);
select results_eq(
  $$select payload ->> 'percent', payload ->> 'budgeted_cents'
    from public.notifications where user_id
      = '22222222-2222-2222-2222-222222222222'$$,
  $$values ('80', '12500')$$,
  'the percentage counts what the previous month left'
);
select results_eq(
  $$select payload ->> 'percent', payload ->> 'budgeted_cents'
    from public.notifications
    where payload ->> 'budget_id' = 'b0000000-0000-0000-0000-000000000001'$$,
  $$values ('100', '-5000')$$,
  'any expense is too much once the previous month left less than nothing'
);

delete from private.alert_events;
delete from public.notifications;
delete from public.transactions
where booked_at >= current_setting('test.m')::date;
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select is_empty(
  $$select * from pg_temp.alerts()$$,
  'without any expense, there is nothing to tell'
);

-- ---------------------------------------------------------------------------
-- What each member sees
-- ---------------------------------------------------------------------------

select results_eq(
  $$select rolcanlogin, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb
    from pg_roles where rolname = 'zeni_member_reader'$$,
  $$values (false, false, false, false, false)$$,
  'row level security stops the role that evaluates budgets'
);
select results_eq(
  $$select roleid::regrole::text from pg_auth_members
    where member = 'zeni_member_reader'::regrole$$,
  $$values ('authenticated')$$,
  'it has the rights of a signed-in user'
);
select is(
  (select proowner::regrole::text from pg_proc
   where oid = 'private.budget_progress_with_rls(uuid,date)'::regprocedure),
  'zeni_member_reader',
  'the function that reads the budgets runs as this role'
);

-- 50 € of Alice's own account counted in Home without being shared: a state
-- the app cannot produce, which RLS hides from Bob all the same.
delete from private.alert_events;
delete from public.budget_versions
where valid_from < current_setting('test.m')::date;
select pg_temp.spend('a0000000-0000-0000-0000-000000000002', 'C4', -4000);
select * from pg_temp.alerts();
delete from private.alert_events;
select pg_temp.spend('a0000000-0000-0000-0000-000000000001', 'HIDDEN', -5000);
update public.transaction_splits s
set space_id = '50000000-0000-0000-0000-000000000001',
    category_id = (
      select id from public.categories
      where space_id = '50000000-0000-0000-0000-000000000001'
        and name_key = 'groceries'
    )
from public.transactions t
where t.id = s.transaction_id and t.raw_label = 'HIDDEN';
delete from private.alert_events;
delete from public.notifications;
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select results_eq(
  $$select * from pg_temp.alerts() where budget = '2'$$,
  $$values ('alice', '2', 80, 9000)$$,
  'a member never gets an alert computed from an account they cannot see'
);

-- Shared, the same expense counts for both.
insert into public.shared_expenses
  (transaction_id, space_id, amount_cents, payer_id, balanced)
select id, '50000000-0000-0000-0000-000000000001', amount_cents,
  '11111111-1111-1111-1111-111111111111', false
from public.transactions where raw_label = 'HIDDEN';
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select results_eq(
  $$select * from pg_temp.alerts() where budget = '2'$$,
  $$values ('bob', '2', 80, 9000)$$,
  'once shared, the expense counts for the other member too'
);

-- The connection feeds no account of Home any more, only a shared expense.
delete from private.alert_events;
update public.accounts set connection_id = null, provider_account_ref = null
where id = 'a0000000-0000-0000-0000-000000000002';
select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
select results_eq(
  $$select * from pg_temp.alerts() where budget = '2'$$,
  $$values ('alice', '2', 80, 9000), ('bob', '2', 80, 9000)$$,
  'the spaces an account shares its expenses in are evaluated as well'
);

-- Same figures as the app, member by member.
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
set local role authenticated;
create temporary table app_view on commit drop as
select budget_id, category_id, currency, available_cents, spent_cents
from public.budget_progress('50000000-0000-0000-0000-000000000001',
  current_setting('test.m')::date);
reset role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select results_eq(
  $$select * from private.budget_progress_as(
      '22222222-2222-2222-2222-222222222222',
      '50000000-0000-0000-0000-000000000001',
      current_setting('test.m')::date)$$,
  $$select * from app_view$$,
  'the server gets the figures the app shows the member'
);
select is(
  current_setting('request.jwt.claims'), '{"role": "service_role"}',
  'the caller gets their identity back'
);
select is_empty(
  $$select * from private.budget_progress_as(
      '44444444-4444-4444-4444-444444444444',
      '50000000-0000-0000-0000-000000000001',
      current_setting('test.m')::date)$$,
  'someone outside the space sees no budget'
);
select throws_ok(
  $$select private.act_as(null)
    from set_config('request.jwt.claim.sub',
      '22222222-2222-2222-2222-222222222222', true)$$,
  '42501', null,
  'the server never evaluates as someone else than it means to'
);

-- ---------------------------------------------------------------------------
-- Access and failures
-- ---------------------------------------------------------------------------

select results_eq(
  $$select r from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.evaluate_alerts(uuid[])',
      'execute')$$,
  $$values ('service_role')$$,
  'only the server evaluates the alerts'
);
set local role authenticated;
select throws_ok(
  $$select 1 from private.alert_events$$,
  '42501', null, 'the record of the alerts is out of reach'
);
select throws_ok(
  $$select * from private.budget_progress_as(
      '11111111-1111-1111-1111-111111111111',
      '50000000-0000-0000-0000-000000000001', current_date)$$,
  '42501', null, 'nobody looks through the eyes of someone else'
);
reset role;
select is_empty(
  $$select r
    from unnest(array['anon', 'authenticated', 'authenticator',
      'service_role']) r
    where pg_has_role(r, 'zeni_member_reader', 'member')$$,
  'nor takes the role that does'
);

delete from private.alert_events;
create or replace function private.space_currency(p_space_id uuid)
returns text language plpgsql as $$
begin
  raise exception 'broken';
end;
$$;
create or replace function private.notify_subscriptions(p_space_id uuid)
returns void language plpgsql as $$
begin
  raise exception 'broken';
end;
$$;
set local role service_role;
select lives_ok(
  $$select public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}')$$,
  'a part that fails does not fail the evaluation'
);
reset role;
select results_eq(
  $$select * from pg_temp.alerts() where budget = '2'$$,
  $$values ('alice', '2', 80, 9000), ('bob', '2', 80, 9000)$$,
  'nor the other parts'
);

select * from finish();
rollback;
