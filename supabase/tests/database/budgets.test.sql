-- Budgets, savings goal, projects and the budget month (milestone 4).
begin;

create extension if not exists pgtap with schema extensions;

select plan(58);

-- ---------------------------------------------------------------------------
-- Budget month
-- ---------------------------------------------------------------------------

select is(
  public.budget_month_start('2026-12-17', 1), '2026-12-01'::date,
  'by default the budget month starts on the 1st'
);

select is(
  public.budget_month_start('2026-12-01', 25), '2026-12-25'::date,
  'it can start on another day'
);

select is(
  public.budget_month_start('2027-02-10', 31), '2027-02-28'::date,
  'a start day past the end of a short month is its last day'
);

select is(
  public.budget_month_of('2026-12-24', 25), '2026-11-01'::date,
  'a day before the start belongs to the previous budget month'
);

select is(
  public.budget_month_of('2026-12-25', 25), '2026-12-01'::date,
  'the start day opens the budget month'
);

select is(
  public.budget_month_of('2027-03-01', 31), '2027-02-01'::date,
  'the month started on the clamped day runs until the next start'
);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice has a current account and a savings account at one bank,
-- Bob an account of his own. M is the current budget month (start day 1),
-- P the previous one.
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
  'test.m', date_trunc('month', current_date::timestamp)::date::text, true
);
select set_config(
  'test.p',
  (date_trunc('month', current_date::timestamp) - interval '1 month')::date::text,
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
   currency, balance_cents)
values
  ('a0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main',
   'EUR', 0),
  ('a0000000-0000-0000-0000-000000000002', current_setting('test.space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-2', 'savings', 'Savings',
   'EUR', 50000);

insert into public.accounts
  (id, owner_space_id, kind, name, currency)
values
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.bob_space')::uuid, 'checking', 'Bob', 'EUR');

set local role service_role;

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  (select jsonb_agg(jsonb_build_object(
     'fingerprint', x.fingerprint,
     'booked_at', x.booked_at,
     'amount_cents', x.amount_cents,
     'currency', 'EUR',
     'raw_label', x.label,
     'status', 'booked'))
   from (values
     ('p1', current_setting('test.p')::date + 2, -3000, 'SUPERMARCHE NORD'),
     ('m1', current_setting('test.m')::date + 1, -4000, 'SUPERMARCHE SUD'),
     ('m2', current_setting('test.m')::date + 2, 500, 'AVOIR SUPERMARCHE'),
     ('m3', current_setting('test.m')::date + 3, -1500, 'BRASSERIE'),
     ('m4', current_setting('test.m')::date + 3, -2000, 'INCONNU'),
     ('m5', current_setting('test.m')::date + 4, 250000, 'SALAIRE'),
     ('m6', current_setting('test.m')::date + 4, 1000, 'VIREMENT AMI'),
     ('m7', current_setting('test.m')::date + 5, -10000, 'VERS EPARGNE'),
     ('m8', current_setting('test.m')::date + 6, -5000, 'LIVRET AUTRE BANQUE')
   ) as x (fingerprint, booked_at, amount_cents, label))
);

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null,
  jsonb_build_array(jsonb_build_object(
    'fingerprint', 's1',
    'booked_at', current_setting('test.m')::date + 5,
    'amount_cents', 10000,
    'currency', 'EUR',
    'raw_label', 'DEPUIS COURANT',
    'status', 'booked'))
);

reset role;

-- A budget that existed last month, with rollover.
insert into public.budgets (id, space_id, category_id, currency)
values (
  'c0000000-0000-0000-0000-000000000001', current_setting('test.space')::uuid,
  (select id from public.categories
   where space_id = current_setting('test.space')::uuid
     and name_key = 'groceries'),
  'EUR'
);
insert into public.budget_versions (budget_id, valid_from, amount_cents, rollover)
values (
  'c0000000-0000-0000-0000-000000000001', current_setting('test.p')::date,
  5000, true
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
  'test.groceries',
  (select id::text from public.categories where name_key = 'groceries'),
  true
);
select set_config(
  'test.food',
  (select id::text from public.categories where name_key = 'food'),
  true
);

do $$
declare
  item record;
begin
  for item in
    select t.id as transaction_id, c.id as category_id
    from (values
      ('p1', 'groceries'), ('m1', 'groceries'), ('m2', 'groceries'),
      ('m3', 'restaurants'), ('m5', 'income'), ('m8', 'savings')
    ) as x (fingerprint, category)
    join public.transactions t on t.fingerprint = x.fingerprint
    join public.categories c on c.name_key = x.category
  loop
    perform public.set_transaction_category(
      item.transaction_id, item.category_id, false, false
    );
  end loop;
end;
$$;

select is(
  (select c.system_kind::text from public.v_transactions v
   join public.categories c on c.id = v.category_id
   join public.transactions t on t.id = v.id
   where t.fingerprint = 'm7'),
  'transfer',
  'the transfer to the savings account is an internal transfer'
);

select results_eq(
  $$select flow::text, sum(amount_cents)::bigint from public.v_budget_flows
    where booked_at >= current_setting('test.m')::date
    group by flow order by flow$$,
  $$values ('expense', -7000::bigint), ('income', 251000::bigint),
    ('savings', -15000::bigint)$$,
  'current-account splits fall into expense, income and savings flows'
);

select results_eq(
  $$select currency, income_cents, spent_cents, saved_cents
    from public.month_summary(current_setting('test.space')::uuid,
      current_setting('test.m')::date)$$,
  $$values ('EUR', 251000::bigint, 7000::bigint, 15000::bigint)$$,
  'the month summary nets refunds, sorts uncategorized amounts by sign and '
  'counts transfers to savings'
);

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries(current_setting('test.space')::uuid,
      current_setting('test.m')::date + 9, 2)$$,
  $$select m.month, s.currency, s.income_cents, s.spent_cents, s.saved_cents
    from (values (current_setting('test.p')::date),
      (current_setting('test.m')::date)) m(month)
    cross join lateral public.month_summary(
      current_setting('test.space')::uuid, m.month) s
    order by m.month, s.currency$$,
  'several months at once are the summary of each of them, in their order'
);

select is(
  (select array_agg(spent_cents order by month)
   from public.month_summaries(current_setting('test.space')::uuid,
     current_setting('test.m')::date, 2)
   where currency = 'EUR'),
  array[
    (select spent_cents from public.month_summary(
       current_setting('test.space')::uuid, current_setting('test.p')::date)
     where currency = 'EUR'),
    7000::bigint
  ],
  'the last of them is the month asked for'
);

select is(
  (select count(distinct month)::int
   from public.month_summaries(current_setting('test.space')::uuid,
     current_setting('test.m')::date, 500)),
  36,
  'never more than three years in one call'
);

select is(
  (select count(distinct month)::int
   from public.month_summaries(current_setting('test.space')::uuid,
     current_setting('test.m')::date, 0)),
  1,
  'and at least the month asked for'
);

select results_eq(
  $$select starts_on, ends_on
    from public.budget_month_bounds(current_setting('test.space')::uuid,
      current_setting('test.m')::date)$$,
  $$select current_setting('test.m')::date,
    (current_setting('test.m')::date + interval '1 month')::date - 1$$,
  'the bounds of the current budget month'
);

-- Budgets

select lives_ok(
  $$select public.set_budget(current_setting('test.space')::uuid,
    current_setting('test.groceries')::uuid, 6000, true)$$,
  'Alice changes her groceries budget'
);

select results_eq(
  $$select valid_from, amount_cents from public.budget_versions
    where budget_id = 'c0000000-0000-0000-0000-000000000001'
    order by valid_from$$,
  $$values (current_setting('test.p')::date, 5000::bigint),
    (current_setting('test.m')::date, 6000::bigint)$$,
  'the change applies from the current month, the past keeps its amount'
);

select lives_ok(
  $$select public.set_budget(current_setting('test.space')::uuid,
    current_setting('test.groceries')::uuid, 6000, true)$$,
  'setting the same amount again'
);

select is(
  (select count(*)::int from public.budget_versions
   where budget_id = 'c0000000-0000-0000-0000-000000000001'),
  2,
  'adds no version'
);

select set_config(
  'test.food_budget',
  public.set_budget(current_setting('test.space')::uuid,
    current_setting('test.food')::uuid, 10000)::text,
  true
);

select set_config(
  'test.total_budget',
  public.set_budget(current_setting('test.space')::uuid, null, 20000)::text,
  true
);

select results_eq(
  $$select budget_id, amount_cents, rollover, carried_cents, available_cents,
      spent_cents
    from public.budget_progress(current_setting('test.space')::uuid,
      current_setting('test.m')::date)
    order by amount_cents$$,
  $$values
    ('c0000000-0000-0000-0000-000000000001'::uuid, 6000::bigint, true,
     2000::bigint, 8000::bigint, 3500::bigint),
    (current_setting('test.food_budget')::uuid, 10000::bigint, false,
     0::bigint, 10000::bigint, 5000::bigint),
    (current_setting('test.total_budget')::uuid, 20000::bigint, false,
     0::bigint, 20000::bigint, 7000::bigint)$$,
  'progress: rollover carries last month''s remainder, a parent budget '
  'counts its subcategories, the total counts every expense'
);

select results_eq(
  $$select budget_id, available_cents, spent_cents
    from public.budget_progress(current_setting('test.space')::uuid,
      current_setting('test.p')::date)$$,
  $$values ('c0000000-0000-0000-0000-000000000001'::uuid, 5000::bigint,
    3000::bigint)$$,
  'last month shows the budgets of last month only'
);

select is(
  (select category_id from public.budgets
   where id = current_setting('test.total_budget')::uuid),
  null,
  'the total budget has no category'
);

select throws_ok(
  $$select public.set_budget(current_setting('test.space')::uuid,
    current_setting('test.groceries')::uuid, 0)$$,
  '22023',
  null,
  'a budget needs a positive amount'
);

select throws_ok(
  $$select public.set_budget(current_setting('test.space')::uuid,
    (select id from public.categories where name_key = 'income'), 1000)$$,
  '22023',
  null,
  'system categories have no budget'
);

select throws_ok(
  $$insert into public.budgets (space_id, currency)
    values (current_setting('test.space')::uuid, 'EUR')$$,
  '42501',
  null,
  'budgets are not written directly'
);

select throws_ok(
  $$update public.budget_versions set amount_cents = 1$$,
  '42501',
  null,
  'nor their versions'
);

select lives_ok(
  $$select public.delete_budget(current_setting('test.food_budget')::uuid)$$,
  'Alice deletes a budget created this month'
);

select is(
  (select count(*)::int from public.budgets
   where id = current_setting('test.food_budget')::uuid),
  0,
  'it leaves no trace'
);

select lives_ok(
  $$select public.delete_budget('c0000000-0000-0000-0000-000000000001')$$,
  'Alice deletes a budget that existed last month'
);

select results_eq(
  $$select valid_from, amount_cents from public.budget_versions
    where budget_id = 'c0000000-0000-0000-0000-000000000001'
    order by valid_from$$,
  $$values (current_setting('test.p')::date, 5000::bigint),
    (current_setting('test.m')::date, null::bigint)$$,
  'it ends this month'
);

select is(
  (select count(*)::int from public.budget_progress(
     current_setting('test.space')::uuid, current_setting('test.m')::date)
   where budget_id = 'c0000000-0000-0000-0000-000000000001'),
  0,
  'and no longer shows this month'
);

select is(
  (select count(*)::int from public.budget_progress(
     current_setting('test.space')::uuid, current_setting('test.p')::date)),
  1,
  'but still shows last month'
);

-- Savings goal and projects

select set_config(
  'test.goal',
  public.set_monthly_savings_goal(
    current_setting('test.space')::uuid, 20000)::text,
  true
);

select is(
  public.set_monthly_savings_goal(current_setting('test.space')::uuid, 12000),
  current_setting('test.goal')::uuid,
  'a space has one monthly savings goal'
);

select set_config(
  'test.trip',
  public.create_project(
    current_setting('test.space')::uuid, ' Trip ', 300000,
    (current_setting('test.m')::date + interval '5 months 9 days')::date,
    'a0000000-0000-0000-0000-000000000002')::text,
  true
);

select set_config(
  'test.car',
  public.create_project(
    current_setting('test.space')::uuid, 'Car', 100000,
    (current_setting('test.m')::date - interval '1 month')::date,
    null, 40000)::text,
  true
);

select results_eq(
  $$select goal_id, kind::text, name, target_cents, saved_cents, months_left,
      monthly_effort_cents
    from public.savings_goal_progress(current_setting('test.space')::uuid,
      current_setting('test.m')::date)
    order by kind, target_cents$$,
  $$values
    (current_setting('test.goal')::uuid, 'monthly', null::text, 12000::bigint,
     15000::bigint, null::integer, null::bigint),
    (current_setting('test.car')::uuid, 'project', 'Car', 100000::bigint,
     40000::bigint, 0, 60000::bigint),
    (current_setting('test.trip')::uuid, 'project', 'Trip', 300000::bigint,
     50000::bigint, 6, 41667::bigint)$$,
  'the monthly goal counts the month''s savings; a project follows its '
  'account or the amount entered, and spreads what is missing over the '
  'months left'
);

select throws_ok(
  $$select public.create_project(current_setting('test.space')::uuid, 'X',
    1000, current_date, 'a0000000-0000-0000-0000-000000000001')$$,
  '22023',
  null,
  'a project follows a savings account, not a current one'
);

select throws_ok(
  $$select public.create_project(current_setting('test.space')::uuid, ' ',
    1000, current_date)$$,
  '22023',
  null,
  'a project needs a name'
);

select throws_ok(
  $$select public.create_project(current_setting('test.space')::uuid, 'X',
    1000, current_date, null, -1)$$,
  '22023',
  null,
  'the amount put aside cannot be negative'
);

select lives_ok(
  $$select public.update_project(current_setting('test.car')::uuid, 'Car',
    100000, current_setting('test.m')::date, null, 100000)$$,
  'Alice updates a project'
);

select is(
  (select monthly_effort_cents from public.savings_goal_progress(
     current_setting('test.space')::uuid, current_setting('test.m')::date)
   where goal_id = current_setting('test.car')::uuid),
  0::bigint,
  'a reached project needs no more effort'
);

select throws_ok(
  $$update public.savings_goals set target_cents = 1$$,
  '42501',
  null,
  'goals are not written directly'
);

-- Budget month start day

select throws_ok(
  $$select public.set_budget_month_start_day(
    current_setting('test.space')::uuid, 0)$$,
  '22023',
  null,
  'the start day is between 1 and 31'
);

select lives_ok(
  $$select public.set_budget_month_start_day(
    current_setting('test.space')::uuid, 25)$$,
  'Alice starts her budget month on the 25th'
);

select results_eq(
  $$select starts_on, ends_on
    from public.budget_month_bounds(current_setting('test.space')::uuid,
      '2026-12-01')$$,
  $$values ('2026-12-25'::date, '2027-01-24'::date)$$,
  'the budget months follow'
);

-- ---------------------------------------------------------------------------
-- As Bob
-- ---------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select is(
  (select count(*)::int from public.budgets)
    + (select count(*)::int from public.budget_versions)
    + (select count(*)::int from public.savings_goals)
    + (select count(*)::int from public.v_budget_flows),
  0,
  'Bob sees none of Alice''s budgets, versions, goals and flows'
);

select is(
  (select count(*)::int from public.month_summary(
     current_setting('test.space')::uuid, current_setting('test.m')::date))
    + (select count(*)::int from public.budget_progress(
     current_setting('test.space')::uuid, current_setting('test.p')::date))
    + (select count(*)::int from public.savings_goal_progress(
     current_setting('test.space')::uuid, current_setting('test.m')::date))
    + (select count(*)::int from public.budget_month_bounds(
     current_setting('test.space')::uuid, current_setting('test.m')::date)),
  0,
  'nor her month summary, budget progress, goal progress and month bounds'
);

select is_empty(
  $$select * from public.month_summaries(current_setting('test.space')::uuid,
    current_setting('test.m')::date, 12)$$,
  'nor any of her months at once'
);

select results_eq(
  $$select currency, income_cents, spent_cents, saved_cents
    from public.month_summary(current_setting('test.bob_space')::uuid,
      current_setting('test.m')::date)$$,
  $$values ('EUR', 0::bigint, 0::bigint, 0::bigint)$$,
  'his own month is empty'
);

select throws_ok(
  $$select public.set_budget(current_setting('test.space')::uuid, null, 100)$$,
  '42501',
  null,
  'Bob cannot set a budget in Alice''s space'
);

select throws_ok(
  $$select public.set_budget(current_setting('test.bob_space')::uuid,
    current_setting('test.groceries')::uuid, 100)$$,
  '42501',
  null,
  'nor use her categories in his own space'
);

select throws_ok(
  $$select public.delete_budget(current_setting('test.total_budget')::uuid)$$,
  '42501',
  null,
  'nor delete her budgets'
);

select throws_ok(
  $$select public.set_monthly_savings_goal(
    current_setting('test.space')::uuid, 100)$$,
  '42501',
  null,
  'nor set her savings goal'
);

select throws_ok(
  $$select public.create_project(current_setting('test.space')::uuid, 'X',
    100, current_date)$$,
  '42501',
  null,
  'nor create a project in her space'
);

select throws_ok(
  $$select public.create_project(current_setting('test.bob_space')::uuid, 'X',
    100, current_date, 'a0000000-0000-0000-0000-000000000002')$$,
  '22023',
  null,
  'nor follow her savings account'
);

select throws_ok(
  $$select public.update_project(current_setting('test.trip')::uuid, 'X',
    100, current_date)$$,
  '42501',
  null,
  'nor change her projects'
);

select throws_ok(
  $$select public.delete_savings_goal(current_setting('test.goal')::uuid)$$,
  '42501',
  null,
  'nor delete her goals'
);

select throws_ok(
  $$select public.set_budget_month_start_day(
    current_setting('test.space')::uuid, 1)$$,
  '42501',
  null,
  'nor change her budget month'
);

-- ---------------------------------------------------------------------------
-- Anonymous
-- ---------------------------------------------------------------------------

set local role anon;

select throws_ok(
  $$select count(*) from public.budgets$$,
  '42501',
  null,
  'anon cannot read budgets'
);

select throws_ok(
  $$select * from public.month_summary(current_setting('test.space')::uuid,
    current_date)$$,
  '42501',
  null,
  'nor run the calculations'
);

select throws_ok(
  $$select * from public.month_summaries(current_setting('test.space')::uuid,
    current_date, 12)$$,
  '42501',
  null,
  'over one month or several'
);

select * from finish();
rollback;
