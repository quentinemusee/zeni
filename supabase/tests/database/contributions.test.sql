-- Contributions to the joint account (V1.1): the monthly need, the shares,
-- the agreement, who a transfer comes from, the month it counts in, the
-- reminders, and what a departure changes.
begin;

create extension if not exists pgtap with schema extensions;

select plan(75);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home" and its joint account; Carol is
-- outside; Alice, Bob and Dan share "Trip", which has no account.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
   '{"full_name": "Alice Martin"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob Morel"}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com',
   '{"full_name": "Carol Petit"}'),
  ('55555555-5555-5555-5555-555555555555', 'dan@example.com',
   '{"full_name": "Dan Roy"}');

insert into public.spaces (id, kind, name)
values
  ('50000000-0000-0000-0000-000000000001', 'shared', 'Home'),
  ('50000000-0000-0000-0000-000000000002', 'shared', 'Trip');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member'),
  ('50000000-0000-0000-0000-000000000002',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000002',
   '22222222-2222-2222-2222-222222222222', 'member'),
  ('50000000-0000-0000-0000-000000000002',
   '55555555-5555-5555-5555-555555555555', 'member');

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
   currency, balance_at)
select v.id::uuid, s.id, v.connection::uuid, v.name,
  v.kind::public.account_kind, v.name, 'EUR', now()
from (values
  ('a0000000-0000-0000-0000-000000000000', 'Home', null,
   'c1000000-0000-0000-0000-000000000000', 'joint', 'checking'),
  ('a0000000-0000-0000-0000-000000000009', 'Home', null,
   'c1000000-0000-0000-0000-000000000000', 'joint savings', 'savings'),
  ('a0000000-0000-0000-0000-000000000001', null,
   '11111111-1111-1111-1111-111111111111',
   'c1000000-0000-0000-0000-000000000000', 'alice', 'checking'),
  ('a0000000-0000-0000-0000-000000000002', null,
   '22222222-2222-2222-2222-222222222222',
   'c2000000-0000-0000-0000-000000000000', 'bob', 'checking')
) as v (id, space, owner, connection, name, kind)
join public.spaces s
  on s.name = v.space or s.personal_owner_id = v.owner::uuid;

create function pg_temp.home()
returns uuid
language sql
immutable
as $$ select '50000000-0000-0000-0000-000000000001'::uuid $$;

create function pg_temp.trip()
returns uuid
language sql
immutable
as $$ select '50000000-0000-0000-0000-000000000002'::uuid $$;

create function pg_temp.who(p_name text)
returns uuid
language sql
as $$
  select p.id from public.profiles p where p.display_name like p_name || '%'
$$;

-- Signs in; a name nobody has signs out.
create function pg_temp.sign_in(p_name text)
returns text
language sql
as $$
  select set_config('request.jwt.claims', coalesce(
    jsonb_build_object('sub', pg_temp.who(p_name), 'role', 'authenticated')
      ::text, ''), true)
$$;

-- Runs a statement as a user of the app.
create function pg_temp.as_user(p_name text, p_sql text)
returns void
language plpgsql
as $$
begin
  perform pg_temp.sign_in(p_name);
  set local role authenticated;
  execute p_sql;
  reset role;
end;
$$;

-- The bank gives a transaction: [{"account", "on", "cents", "label"}].
create function pg_temp.bank(p_lines jsonb)
returns void
language plpgsql
as $$
declare
  line record;
begin
  for line in
    select x.account, jsonb_agg(jsonb_build_object(
      'fingerprint', concat(x.label, x."on", x.cents),
      'booked_at', x."on", 'amount_cents', x.cents, 'raw_label', x.label,
      'currency', 'EUR', 'status', coalesce(x.status, 'booked'))) as lines
    from jsonb_to_recordset(p_lines) as x (account text, "on" date,
      cents bigint, label text, status text)
    group by x.account
  loop
    perform public.bank_ingest_transactions(a.id, null, line.lines)
    from public.accounts a where a.name = line.account;
  end loop;
end;
$$;

create function pg_temp.id_of(p_label text)
returns uuid
language sql
as $$
  select t.id from public.transactions t where t.raw_label = p_label
$$;

-- Who each transfer comes from.
create function pg_temp.senders()
returns table (label text, who text, source text)
language sql
as $$
  select t.raw_label, p.display_name, c.source::text
  from public.contributions c
  join public.transactions t on t.id = c.transaction_id
  left join public.profiles p on p.id = c.user_id
  order by t.raw_label collate "C";
$$;

create function pg_temp.this_month()
returns date
language sql
as $$ select date_trunc('month', current_date)::date $$;

create function pg_temp.next_month()
returns date
language sql
as $$ select (date_trunc('month', current_date) + interval '1 month')::date $$;

-- ---------------------------------------------------------------------------
-- Days
-- ---------------------------------------------------------------------------

select results_eq(
  $$select private.contribution_due_on(x.month::date, x.start_day, x.due_day)
    from (values
      (1, '2026-12-01', 1, 5), (2, '2026-12-01', 25, 28),
      (3, '2026-12-01', 25, 3), (4, '2027-02-01', 1, 31),
      (5, '2027-01-01', 30, 29)
    ) as x (rank, month, start_day, due_day) order by x.rank$$,
  $$values ('2026-12-05'::date), ('2026-12-28'), ('2027-01-03'),
    ('2027-02-28'), ('2027-02-27')$$,
  'transfers are expected once in each budget month'
);

select results_eq(
  $$select private.working_days_after(x.day::date, 2)
    from (values (1, '2026-12-07'), (2, '2026-12-11'), (3, '2026-12-12'),
      (4, '2026-12-10')) as x (rank, day) order by x.rank$$,
  $$values ('2026-12-09'::date), ('2026-12-15'), ('2026-12-15'),
    ('2026-12-14')$$,
  'two working days leave the week-ends out'
);

-- ---------------------------------------------------------------------------
-- The need
-- ---------------------------------------------------------------------------

create function pg_temp.category(p_key text)
returns uuid
language sql
as $$
  select c.id from public.categories c
  where c.space_id = pg_temp.home() and c.name_key = p_key
$$;

create function pg_temp.budget(p_category uuid, p_cents bigint)
returns uuid
language sql
as $$
  with b as (
    insert into public.budgets (space_id, category_id, currency)
    values (pg_temp.home(), p_category, 'EUR')
    returning id
  ), v as (
    insert into public.budget_versions (budget_id, valid_from, amount_cents)
    select b.id, '2020-01-01', p_cents from b
  )
  select b.id from b
$$;

create function pg_temp.need()
returns table (kind text, what text, cents bigint)
language plpgsql
as $$
begin
  perform pg_temp.sign_in('Alice');
  set local role authenticated;
  create temporary table need on commit drop as
  select * from public.contribution_need(pg_temp.home(), pg_temp.this_month());
  reset role;
  return query
  select n.kind,
    coalesce(p.name, t.raw_label, c.name_key, g.name, n.kind), n.amount_cents
  from need n
  left join public.provisions p on p.id = n.item_id
  left join public.transactions t on t.id = n.item_id
  left join public.budgets b on b.id = n.item_id
  left join public.categories c on c.id = b.category_id
  left join public.savings_goals g on g.id = n.item_id;
  drop table need;
end;
$$;

select is_empty('select * from pg_temp.need()', 'a new space needs nothing');

-- A category and one of its subcategories, a subcategory alone, a regular
-- expense, a provision, projects.
select pg_temp.budget(c.parent_id, 40000)
from public.categories c where c.id = pg_temp.category('groceries');
select pg_temp.budget(pg_temp.category('groceries'), 30000);
insert into public.provisions (space_id, name, category_id, amount_cents,
  currency, starts_on)
values
  (pg_temp.home(), 'Tax', null, 120000, 'EUR', pg_temp.this_month()),
  (pg_temp.home(), 'Party', pg_temp.category('groceries'), 12000, 'EUR',
   pg_temp.this_month());
insert into public.provision_due_dates (provision_id, due_month, due_day)
select p.id,
  extract(month from pg_temp.this_month() + interval '11 months')::integer, 28
from public.provisions p;
select pg_temp.bank(jsonb_agg(jsonb_build_object('account', 'joint',
  'on', (pg_temp.this_month() - make_interval(months => n))::date + 7,
  'cents', x.cents, 'label', x.label)))
from generate_series(1, 3) n,
  (values (-3000, 'INTERNET BOX'), (-9000, 'SUPERMARKET')) as x (cents, label);
update public.transaction_splits s
set category_id = pg_temp.category('groceries')
from public.transactions t
where t.id = s.transaction_id and t.raw_label = 'SUPERMARKET';
insert into public.savings_goals (space_id, kind, name, target_cents,
  currency, due_on)
values (pg_temp.home(), 'project', 'Boat', 600000, 'EUR',
  (pg_temp.this_month() + interval '5 months')::date);

select results_eq(
  'select * from pg_temp.need()',
  format($$values ('budget', %L, 40000::bigint),
    ('provision', 'Tax', 10000), ('recurring', 'INTERNET BOX', 3000),
    ('savings', 'Boat', 100000)$$,
    (select p.name_key from public.categories c
     join public.categories p on p.id = c.parent_id
     where c.id = pg_temp.category('groceries'))),
  'the need adds what the space plans, without counting anything twice'
);

insert into public.savings_goals (space_id, kind, target_cents, currency)
values (pg_temp.home(), 'monthly', 20000, 'EUR');
select results_eq(
  $$select what, cents from pg_temp.need() where kind = 'savings'$$,
  $$values ('savings', 20000::bigint)$$,
  'a monthly goal stands for the projects it fills'
);

select set_config('test.whole', pg_temp.budget(null, 150000)::text, true);
select results_eq(
  $$select kind, cents from pg_temp.need()$$,
  $$values ('budget', 150000::bigint), ('savings', 20000)$$,
  'the budget of the whole month covers every expense, never the savings'
);

select pg_temp.sign_in('Carol');
set local role authenticated;
select is_empty(
  $$select * from public.contribution_need(
    '50000000-0000-0000-0000-000000000001', current_date)$$,
  'who is not a member learns nothing of the need'
);
reset role;
select pg_temp.sign_in('Alice');
set local role authenticated;
select is_empty(
  $$select n.* from public.spaces s,
      lateral public.contribution_need(s.id, current_date) n
    where s.kind = 'personal'$$,
  'a personal space has no contribution'
);
reset role;

-- ---------------------------------------------------------------------------
-- The shares
-- ---------------------------------------------------------------------------

create function pg_temp.incomes(p_alice bigint, p_bob bigint)
returns void
language sql
as $$
  update public.profiles p
  set monthly_income_cents = case p.id when pg_temp.who('Alice')
      then p_alice else p_bob end,
    income_visible = true
  where p.id in (pg_temp.who('Alice'), pg_temp.who('Bob'));
$$;

-- What Alice, Bob and Dan pay.
create function pg_temp.shares(p_space uuid, p_mode text, p_need bigint)
returns bigint[]
language sql
as $$
  select array_agg((x.value)::bigint order by p.display_name)
  from jsonb_each_text(private.contribution_shares(
    p_space, p_mode::public.contribution_mode, p_need)) x
  join public.profiles p on p.id::text = x.key
$$;

select pg_temp.incomes(240000, 160000);
select results_eq(
  $$select pg_temp.shares(x.space, x.mode, x.need) from (values
      (1, pg_temp.home(), 'income_ratio', 100000::bigint),
      (2, pg_temp.home(), 'equal', 100000),
      (3, pg_temp.home(), 'equal', 100100),
      (4, pg_temp.home(), 'equal', 100001),
      (5, pg_temp.trip(), 'equal', 100000),
      (6, pg_temp.trip(), 'equal', 100001),
      (7, pg_temp.trip(), 'equal', 100)
    ) as x (rank, space, mode, need) order by x.rank$$,
  $$values
    (array[60000, 40000]::bigint[]),
    (array[50000, 50000]),
    (array[50100, 50000]),
    (array[50001, 50000]),
    (array[33400, 33300, 33300]),
    (array[33334, 33334, 33333]),
    (array[100, 0, 0])$$,
  'the need is divided in whole euros when it is one, to the last cent'
);
select pg_temp.incomes(200000, 100000);
select is(
  pg_temp.shares(pg_temp.home(), 'income_ratio', 100000),
  array[66700, 33300]::bigint[],
  'what the division leaves goes to the largest remainder'
);
select pg_temp.incomes(200000, 0);
select is(
  pg_temp.shares(pg_temp.home(), 'income_ratio', 100000),
  array[100000, 0]::bigint[],
  'who earns nothing pays nothing'
);

-- ---------------------------------------------------------------------------
-- Agreeing
-- ---------------------------------------------------------------------------

create function pg_temp.propose(
  p_name text,
  p_mode text,
  p_need bigint default 100000,
  p_day integer default 31,
  p_shares jsonb default null,
  p_space uuid default pg_temp.home()
)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    'select public.propose_contributions(%L, %L, %L, %L, %L)',
    p_space, p_mode, p_need, p_day, (
      select jsonb_object_agg(pg_temp.who(x.key), x.value)
      from jsonb_each(p_shares) x
    )));
$$;

create function pg_temp.answer(p_name text, p_accept boolean default true)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    'select public.respond_to_request(%L, %L)', r.id, p_accept))
  from public.space_requests r where r.status = 'pending';
$$;

create function pg_temp.plans()
returns table (month date, mode text, need bigint, day integer, alice bigint,
  bob bigint)
language sql
as $$
  select p.valid_from, p.mode::text, p.need_cents, p.due_day,
    (p.shares ->> pg_temp.who('Alice')::text)::bigint,
    (p.shares ->> pg_temp.who('Bob')::text)::bigint
  from public.contribution_plans p
  where p.space_id = pg_temp.home()
  order by 1;
$$;

select throws_ok(
  $$select pg_temp.propose('Carol', 'equal')$$, '42501', null,
  'only a member proposes'
);
select throws_ok(
  $$select pg_temp.propose('Alice', 'equal', p_space => (
    select s.id from public.spaces s
    where s.personal_owner_id = pg_temp.who('Alice')))$$,
  '42501', null,
  'nobody contributes to a personal space'
);
select throws_ok(
  $$select pg_temp.propose('Alice', 'equal', 0)$$, '22023', null,
  'a need of nothing is refused'
);
select throws_ok(
  $$select pg_temp.propose('Alice', 'equal', 1000, 32)$$, '22023', null,
  'a day is one of a month'
);
select throws_ok(
  format($$select pg_temp.propose('Alice', 'custom', 1000, 5, %L)$$, x.shares),
  '22023', null, x.why
)
from (values
  ('{"Alice": 400, "Bob": 500}', 'the shares add up to the need'),
  ('{"Alice": 1200, "Bob": -200}', 'nobody pays less than nothing'),
  ('{"Alice": 500, "Carol": 500}', 'only the members have a share'),
  ('{"Alice": "all", "Bob": 1000}', 'a share is an amount'),
  (null, 'free shares are given')
) as x (shares, why);

update public.profiles set income_visible = false
where id = pg_temp.who('Bob');
select throws_ok(
  $$select pg_temp.propose('Alice', 'income_ratio')$$, '22023', null,
  'shares in proportion would tell an income that is not shown'
);
update public.profiles
set income_visible = true, monthly_income_cents = null
where id = pg_temp.who('Bob');
select throws_ok(
  $$select pg_temp.propose('Alice', 'income_ratio')$$, '22023', null,
  'and need every income'
);
select pg_temp.incomes(0, 0);
select throws_ok(
  $$select pg_temp.propose('Alice', 'income_ratio')$$, '22023', null,
  'and one at least'
);
select pg_temp.incomes(240000, 160000);

select pg_temp.propose('Alice', 'equal', 90000);
select is_empty('select * from pg_temp.plans()',
  'a proposal waits for the others');
select pg_temp.propose('Bob', 'income_ratio');
select results_eq(
  $$select r.payload ->> 'mode', r.status::text
    from public.space_requests r order by r.payload ->> 'mode'$$,
  $$values ('equal', 'cancelled'), ('income_ratio', 'pending')$$,
  'a new proposal replaces the one they were looking at'
);
select pg_temp.answer('Alice');
select results_eq(
  'select * from pg_temp.plans()',
  $$select pg_temp.this_month(), 'income_ratio', 100000::bigint, 31,
    60000::bigint, 40000::bigint$$,
  'once agreed, it asks for this month what can still come in time'
);
select is(
  (select p.computed_cents from public.contribution_plans p),
  170000::bigint,
  'a plan remembers the need it was made for'
);

select pg_temp.as_user('Bob', format(
  'select public.set_trust_all(%L, true)', pg_temp.home()));
select pg_temp.propose('Alice', 'custom', 100000, 31,
  '{"Alice": 70000, "Bob": 30000}');
select results_eq(
  'select alice, bob from pg_temp.plans()',
  'values (70000::bigint, 30000::bigint)',
  'who trusts the others is not asked'
);
select pg_temp.as_user('Bob', format(
  'select public.revert_request(%L)', r.id))
from public.space_requests r
where r.status = 'applied' and r.payload ->> 'mode' = 'custom';
select results_eq(
  'select mode, alice, bob from pg_temp.plans()',
  $$values ('income_ratio', 60000::bigint, 40000::bigint)$$,
  'but undoes what they do not want'
);

-- An older plan stays for the months behind; a stop asks nothing any more.
update public.contribution_plans
set valid_from = (valid_from - interval '3 months')::date;
select pg_temp.as_user('Alice', format(
  'select public.stop_contributions(%L)', pg_temp.home()));
select results_eq(
  'select * from pg_temp.plans()',
  $$values
    ((pg_temp.this_month() - interval '3 months')::date, 'income_ratio',
      100000::bigint, 31, 60000::bigint, 40000::bigint),
    (pg_temp.this_month(), null, null, null, null, null)$$,
  'stopping changes nothing to the months behind'
);
select pg_temp.as_user('Bob', format(
  'select public.revert_request(%L)', r.id))
from public.space_requests r
where r.status = 'applied' and r.payload ? 'deleted';
select results_eq(
  'select mode, alice from pg_temp.plans()',
  $$values ('income_ratio', 60000::bigint), ('income_ratio', 60000)$$,
  'undoing the stop brings the plan back'
);
select throws_ok(
  $$select pg_temp.as_user('Carol', format(
    'select public.stop_contributions(%L)', pg_temp.home()))$$,
  '42501', null, 'only a member stops the contributions'
);

-- The month a plan starts in.
delete from public.contribution_plans;
select results_eq(
  $$select private.contribution_start(pg_temp.home(), x.day, x.today::date)
    from (values (1, 5, '2026-12-05'), (2, 5, '2026-12-06'),
      (3, null, '2026-12-31')) as x (rank, day, today) order by x.rank$$,
  $$values ('2026-12-01'::date), ('2027-01-01'), ('2026-12-01')$$,
  'a plan starts with the first transfers still to come'
);
insert into public.contribution_plans
values (pg_temp.home(), '2026-01-01', 'equal', 100000, 0, 'EUR', 10, '{}');
select results_eq(
  $$select private.contribution_start(pg_temp.home(), x.day, x.today::date)
    from (values (1, 28, '2026-12-10'), (2, 28, '2026-12-11'),
      (3, null, '2026-12-11')) as x (rank, day, today) order by x.rank$$,
  $$values ('2026-12-01'::date), ('2027-01-01'), ('2027-01-01')$$,
  'and leaves alone a month whose transfers already came'
);
delete from public.contribution_plans;

-- ---------------------------------------------------------------------------
-- Who may do what
-- ---------------------------------------------------------------------------

select results_eq(
  $$select r.name, t.name, p.name
    from unnest(array['anon', 'authenticated']) as r (name),
      unnest(array['public.contribution_plans', 'public.contributions'])
        as t (name),
      unnest(array['select', 'insert', 'update', 'delete']) as p (name)
    where has_table_privilege(r.name, t.name, p.name) order by 2$$,
  $$values ('authenticated', 'public.contribution_plans', 'select'),
    ('authenticated', 'public.contributions', 'select')$$,
  'the tables are only read'
);
select is_empty(
  $$select p.proname from pg_proc p
    where (p.pronamespace = 'public'::regnamespace
        and p.proname ~ 'contribution'
        and has_function_privilege('anon', p.oid, 'execute'))
      or (p.pronamespace = 'private'::regnamespace
        and (p.proname ~ 'contribution'
          or p.proname in ('unknown_transfers', 'working_days_after'))
        and (has_function_privilege('anon', p.oid, 'execute')
          or has_function_privilege('authenticated', p.oid, 'execute')))$$,
  'anon calls nothing, and the app nothing private'
);

-- ---------------------------------------------------------------------------
-- Who a transfer comes from
-- ---------------------------------------------------------------------------

delete from public.transactions;
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 40,
    'cents', 60000, 'label', 'VIR SEPA MARTIN ALICE'),
  jsonb_build_object('account', 'joint', 'on', current_date - 40,
    'cents', 1000, 'label', 'VIR BOB MOREL ET ALICE MARTIN'),
  jsonb_build_object('account', 'joint', 'on', current_date - 40,
    'cents', 2000, 'label', 'REMBOURSEMENT MARTINIQUE ALICE'),
  jsonb_build_object('account', 'joint', 'on', current_date - 40,
    'cents', -3000, 'label', 'VIR BOB MOREL'),
  jsonb_build_object('account', 'joint', 'on', current_date - 40,
    'cents', 3500, 'label', 'ATTENTE BOB MOREL', 'status', 'pending'),
  jsonb_build_object('account', 'joint savings', 'on', current_date - 40,
    'cents', 4000, 'label', 'EPARGNE BOB MOREL'),
  jsonb_build_object('account', 'alice', 'on', current_date - 40,
    'cents', 5000, 'label', 'CADEAU BOB MOREL')
));
select results_eq(
  'select * from pg_temp.senders()',
  $$values ('VIR SEPA MARTIN ALICE', 'Alice Martin', 'auto')$$,
  'the whole name of one member tells who a transfer comes from'
);

-- The same amount left a personal account that the space sees in full.
insert into public.account_visibilities (account_id, space_id, level)
select a.id, pg_temp.home(), 'full'
from public.accounts a where a.provider_account_ref = 'bob';
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 30,
    'cents', 40000, 'label', 'VIR INST'),
  jsonb_build_object('account', 'joint', 'on', current_date - 29,
    'cents', 41000, 'label', 'VIR AUTRE')
));
select is_empty(
  $$select * from pg_temp.senders() where label in ('VIR INST', 'VIR AUTRE')$$,
  'a transfer nothing explains stays without a sender'
);
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'bob', 'on', current_date - 32,
    'cents', -40000, 'label', 'VERS COMMUN'),
  jsonb_build_object('account', 'bob', 'on', current_date - 33,
    'cents', -41000, 'label', 'TROP TOT')
));
select results_eq(
  $$select * from pg_temp.senders() where label like 'VIR I%'
    or label like 'VIR A%'$$,
  $$values ('VIR INST', 'Bob Morel', 'auto')$$,
  'a transfer that left the account of a member within three days is theirs'
);
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 31,
    'cents', 40000, 'label', 'DEPOT')
));
select is_empty(
  $$select * from pg_temp.senders() where label = 'DEPOT'$$,
  'and explains only one'
);

-- Saying it by hand.
create function pg_temp.tell(p_who text, p_label text, p_sender text)
returns void
language sql
as $$
  select pg_temp.as_user(p_who, format(
    'select public.set_contribution(%L, %L)', pg_temp.id_of(p_label),
    pg_temp.who(p_sender)));
$$;

select throws_ok(
  $$select pg_temp.tell('Carol', 'DEPOT', 'Bob')$$, '42501', null,
  'only a member says who a transfer comes from'
);
select throws_ok(
  $$select pg_temp.tell('Alice', 'DEPOT', 'Carol')$$, '22023', null,
  'and it comes from a member'
);
select throws_ok(
  format($$select pg_temp.tell('Alice', %L, 'Bob')$$, x.label),
  '42501', null, x.why
)
from (values
  ('VIR BOB MOREL', 'an expense is no contribution'),
  ('ATTENTE BOB MOREL', 'nor a pending transfer'),
  ('EPARGNE BOB MOREL', 'nor a transfer to the savings'),
  ('CADEAU BOB MOREL', 'nor one to a personal account')
) as x (label, why);

select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 20,
    'cents', 9000, 'label', 'DEPOT 20'),
  jsonb_build_object('account', 'joint', 'on', current_date - 20,
    'cents', 9100, 'label', 'VIR AUTRE 20')
));
select pg_temp.tell('Alice', 'DEPOT', 'Bob');
select pg_temp.tell('Alice', 'VIR AUTRE', null);
select results_eq(
  $$select * from pg_temp.senders() where label ~ 'DEPOT|AUTRE'$$,
  $$values ('DEPOT', 'Bob Morel', 'manual'),
    ('DEPOT 20', 'Bob Morel', 'auto'),
    ('VIR AUTRE', null, 'rejected'), ('VIR AUTRE 20', null, 'rejected')$$,
  'the transfers with the same label follow what was said'
);
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 10,
    'cents', 9200, 'label', 'DEPOT 21')
));
select pg_temp.tell('Bob', 'DEPOT 21', 'Alice');
select results_eq(
  $$select * from pg_temp.senders() where label ~ 'DEPOT'$$,
  $$values ('DEPOT', 'Bob Morel', 'manual'),
    ('DEPOT 20', 'Alice Martin', 'auto'),
    ('DEPOT 21', 'Alice Martin', 'manual')$$,
  'the last word counts, and changes nothing said before'
);
select pg_temp.tell('Bob', 'VIR SEPA MARTIN ALICE', 'Bob');
select pg_temp.tell('Bob', 'VIR SEPA MARTIN ALICE', 'Alice');
select results_eq(
  $$select who, source from pg_temp.senders() where label ~ 'SEPA'$$,
  $$values ('Alice Martin', 'manual')$$,
  'a member can change their mind'
);

select pg_temp.sign_in('Bob');
set local role authenticated;
select results_eq(
  $$select (select count(*) from public.contributions),
    (select count(*) from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001')),
    (select count(*) > 0 from public.contribution_months(
      '50000000-0000-0000-0000-000000000001'))$$,
  'values (7::bigint, 7::bigint, true)',
  'a member sees who every transfer comes from'
);
reset role;
select pg_temp.sign_in('Carol');
set local role authenticated;
select results_eq(
  $$select (select count(*) from public.contributions),
    (select count(*) from public.contribution_plans),
    (select count(*) from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001')),
    (select count(*) from public.contribution_months(
      '50000000-0000-0000-0000-000000000001'))$$,
  'values (0::bigint, 0::bigint, 0::bigint, 0::bigint)',
  'who is outside sees nothing'
);
reset role;

-- Nothing but the amount: expected these days from one member, or from two.
delete from public.transactions;
insert into public.contribution_plans
values (pg_temp.home(), pg_temp.this_month(), 'custom', 100000, 0, 'EUR',
  extract(day from current_date),
  jsonb_build_object(pg_temp.who('Alice'), 60000, pg_temp.who('Bob'), 40000));
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date - 1,
    'cents', 40050, 'label', 'VIR INST'),
  jsonb_build_object('account', 'joint', 'on', current_date,
    'cents', 40000, 'label', 'VIR EXPRESS'),
  jsonb_build_object('account', 'joint', 'on', current_date,
    'cents', 59000, 'label', 'ASSURANCE')
));
select results_eq(
  'select * from pg_temp.senders()',
  $$values ('VIR INST', 'Bob Morel', 'auto')$$,
  'the amount one member owes tells it is theirs, once'
);
delete from public.transactions;
update public.contribution_plans
set shares = jsonb_build_object(pg_temp.who('Alice'), 50000,
  pg_temp.who('Bob'), 50000);
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', current_date,
    'cents', 50000, 'label', 'VIR INST'),
  jsonb_build_object('account', 'joint', 'on', current_date - 11,
    'cents', 50000, 'label', 'VIR EXPRESS'),
  jsonb_build_object('account', 'joint', 'on', current_date,
    'cents', 2000, 'label', 'ASSURANCE')
));
select pg_temp.sign_in('Bob');
set local role authenticated;
select results_eq(
  $$select t.raw_label, x.status, x.user_id
    from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001') x
    join public.transactions t on t.id = x.transaction_id$$,
  $$values ('VIR INST', 'unknown', null::uuid)$$,
  'what two members may have sent is asked, and nothing else'
);
reset role;
select pg_temp.tell('Bob', 'VIR INST', 'Bob');
select pg_temp.sign_in('Bob');
set local role authenticated;
select results_eq(
  $$select x.status, x.user_id, x.month, x.exceptional
    from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001') x$$,
  $$values ('known', '22222222-2222-2222-2222-222222222222'::uuid,
    date_trunc('month', current_date)::date, false)$$,
  'and settled by one of them'
);
reset role;

-- A plan explains what came before it.
delete from public.contribution_plans;
delete from public.transactions;
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'joint', 'on', (
      select private.contribution_due_on(pg_temp.this_month(), 1, 31) - 1
    ), 'cents', 40000, 'label', 'VIR INST')
));
select pg_temp.propose('Alice', 'income_ratio');
select results_eq(
  'select * from pg_temp.senders()',
  $$values ('VIR INST', 'Bob Morel', 'auto')$$,
  'a new plan recognizes the transfers that wait'
);
delete from public.contribution_plans;

-- Two halves of one movement leave nothing behind.
select pg_temp.bank(jsonb_build_array(
  jsonb_build_object('account', 'bob', 'on', current_date,
    'cents', -100, 'label', 'VERS COMMUN')
));
update public.transactions
set transfer_pair_id = pg_temp.id_of('VERS COMMUN')
where id = pg_temp.id_of('VIR INST');
select private.match_contributions(pg_temp.home());
select is_empty(
  $$select * from pg_temp.senders() where label = 'VIR INST'$$,
  'a transfer between two accounts of the space is no contribution'
);

-- ---------------------------------------------------------------------------
-- The month a transfer counts in
-- ---------------------------------------------------------------------------

delete from public.transactions;
insert into public.contribution_plans
select pg_temp.home(), x.month::date, 'custom', 100000, 0, 'EUR', x.day,
  jsonb_build_object(pg_temp.who('Alice'), 66667, pg_temp.who('Bob'), 33333)
from (values ('2026-03-01', 3), ('2026-09-01', 31)) as x (month, day);

create function pg_temp.pay(p_name text, p_on date, p_cents bigint)
returns void
language sql
as $$
  with t as (
    insert into public.transactions (account_id, fingerprint, booked_at,
      amount_cents, currency, raw_label, status)
    values ('a0000000-0000-0000-0000-000000000000',
      concat(p_name, p_on, p_cents), p_on, p_cents, 'EUR', 'X', 'booked')
    returning id
  )
  insert into public.contributions
  select t.id, pg_temp.home(), pg_temp.who(p_name), 'manual' from t
$$;

create function pg_temp.ledger(p_name text)
returns table (booked_at date, cents bigint, month text, exceptional boolean)
language sql
as $$
  select l.booked_at, l.amount_cents, to_char(l.month, 'YYYY-MM'),
    l.exceptional
  from private.contribution_ledger(pg_temp.home()) l
  where l.user_id = pg_temp.who(p_name)
$$;

select pg_temp.pay('Alice', x.day::date, x.cents)
from (values
  ('2026-02-04', 60000), ('2026-03-03', 66600), ('2026-03-20', 5000),
  ('2026-03-24', 66700), ('2026-04-28', 30000), ('2026-05-02', 36700),
  ('2026-05-20', 66700), ('2026-07-01', 66700), ('2026-07-02', 66700),
  ('2026-07-15', 66700), ('2026-10-02', 66700), ('2026-10-31', 66700),
  ('2026-12-20', 66700), ('2026-12-31', 66700)
) as x (day, cents);
select results_eq(
  $$select * from pg_temp.ledger('Alice')$$,
  $$values
    ('2026-02-04'::date, 60000::bigint, '2026-02', false),
    ('2026-03-03', 66600, '2026-03', false),
    ('2026-03-20', 5000, '2026-03', true),
    ('2026-03-24', 66700, '2026-04', false),
    ('2026-04-28', 30000, '2026-05', false),
    ('2026-05-02', 36700, '2026-05', false),
    ('2026-05-20', 66700, '2026-05', true),
    ('2026-07-01', 66700, '2026-07', false),
    ('2026-07-02', 66700, '2026-06', false),
    ('2026-07-15', 66700, '2026-07', true),
    ('2026-10-02', 66700, '2026-09', false),
    ('2026-10-31', 66700, '2026-10', false),
    ('2026-12-20', 66700, '2026-12', false),
    ('2026-12-31', 66700, '2026-11', false)$$,
  'a transfer pays its month, else one near that waits for it'
);

update public.accounts set balance_at = '2026-07-08'
where owner_space_id = pg_temp.home();
create function pg_temp.months(p_name text, p_today date)
returns table (month text, expected bigint, received bigint, extra bigint,
  arrived_on date, is_late boolean)
language sql
as $$
  select to_char(x.month, 'YYYY-MM'), x.expected_cents, x.received_cents,
    x.extra_cents, x.arrived_on, x.is_late
  from private.contribution_months_at(pg_temp.home(), p_today) x
  where x.user_id = pg_temp.who(p_name)
$$;
select results_eq(
  $$select * from pg_temp.months('Alice', '2026-07-16')
    where month < '2026-09'$$,
  $$values
    ('2026-08', 66667::bigint, 0::bigint, 0::bigint, null::date, false),
    ('2026-07', 66667, 66700, 66700, '2026-07-01', false),
    ('2026-06', 66667, 66700, 0, '2026-07-02', false),
    ('2026-05', 66667, 66700, 66700, '2026-05-02', false),
    ('2026-04', 66667, 66700, 0, '2026-03-24', false),
    ('2026-03', 66667, 66600, 5000, '2026-03-03', false),
    ('2026-02', null, 60000, 0, null, false)$$,
  'each month tells what was asked, what came, and when'
);

-- Bob never paid; the third of July 2026 is a Friday.
select results_eq(
  $$select x.today, y.is_late
    from (values ('2026-07-07'::date), ('2026-07-08')) as x (today),
      lateral pg_temp.months('Bob', x.today) y
    where y.month = '2026-07' order by 1$$,
  $$values ('2026-07-07'::date, false), ('2026-07-08', true)$$,
  'a transfer is late two working days after it was expected'
);
update public.accounts set balance_at = '2026-07-06'
where owner_space_id = pg_temp.home();
select results_eq(
  $$select is_late from pg_temp.months('Bob', '2026-07-20')
    where month = '2026-07'$$,
  'values (false)',
  'nobody is late while the bank was not read'
);
-- The bank stopped on the first of July. A file imported months later tells
-- the days up to its last line, not up to the day it is imported.
update public.accounts set balance_at = '2026-07-01'
where owner_space_id = pg_temp.home();
select pg_temp.as_user('Alice', $$select public.import_lines(
  '10000000-0000-0000-0000-000000000001',
  'a0000000-0000-0000-0000-000000000000',
  '[{"line": 1, "booked_at": "2026-07-06", "amount_cents": -100,
     "raw_label": "CB FILE", "choice": "add"}]')$$);
select results_eq(
  $$select is_late from pg_temp.months('Bob', '2026-07-20')
    where month = '2026-07'$$,
  'values (false)',
  'nor after the last day of a file'
);
select pg_temp.as_user('Alice', $$select public.import_lines(
  '10000000-0000-0000-0000-000000000002',
  'a0000000-0000-0000-0000-000000000000',
  '[{"line": 1, "booked_at": "2026-07-08", "amount_cents": -100,
     "raw_label": "CB FILE", "choice": "add"}]')$$);
select results_eq(
  $$select is_late from pg_temp.months('Bob', '2026-07-20')
    where month = '2026-07'$$,
  'values (true)',
  'a file that goes far enough tells who is late'
);
select pg_temp.as_user('Alice', format(
  $$select public.undo_import('10000000-0000-0000-0000-00000000000%s')$$, n))
from (values (2), (1)) as x (n);
update public.accounts set balance_at = '2026-07-06'
where owner_space_id = pg_temp.home();
-- Its balance typed today tells nothing of what arrived: only what was
-- entered does, up to the fifteenth of July.
update public.accounts
set connection_id = null, provider_account_ref = null,
  balance_at = '2026-10-20'
where id = 'a0000000-0000-0000-0000-000000000000';
update public.transactions
set account_id = 'a0000000-0000-0000-0000-000000000009'
where booked_at > '2026-07-20';
select results_eq(
  $$select x.month, y.is_late
    from (values ('2026-07', '2026-07-20'::date), ('2026-08', '2026-08-20'))
        as x (month, today),
      lateral pg_temp.months('Bob', x.today) y
    where y.month = x.month order by 1$$,
  $$values ('2026-07', true), ('2026-08', false)$$,
  'an account kept by hand is known up to its last transaction'
);
update public.accounts
set connection_id = 'c1000000-0000-0000-0000-000000000000',
  provider_account_ref = 'joint', balance_at = '2026-07-20'
where id = 'a0000000-0000-0000-0000-000000000000';
update public.transactions
set account_id = 'a0000000-0000-0000-0000-000000000000';

-- ---------------------------------------------------------------------------
-- Reminders
-- ---------------------------------------------------------------------------

create function pg_temp.reminders()
returns table (who text, month text, received bigint)
language sql
as $$
  select p.display_name, n.payload ->> 'month',
    (n.payload ->> 'received_cents')::bigint
  from public.notifications n
  join public.profiles p on p.id = n.user_id
  where n.kind = 'contribution_missing'
  order by 2, 1;
$$;

select pg_temp.pay('Bob', '2026-07-04', 10000);
update public.notification_settings set contribution_reminders = false
where user_id = pg_temp.who('Bob');
select private.remind_contributions('2026-07-20');
select is_empty('select * from pg_temp.reminders()',
  'who does not want reminders has none');
update public.notification_settings set contribution_reminders = true;
select private.remind_contributions('2026-07-20');
select private.remind_contributions('2026-07-21');
select results_eq(
  'select * from pg_temp.reminders()',
  $$values ('Bob Morel', '2026-06-01', 0::bigint),
    ('Bob Morel', '2026-07-01', 10000)$$,
  'only who is late is reminded, once of each month, and of no older one'
);
select results_eq(
  $$select n.payload - 'received_cents' from public.notifications n
    where n.payload ->> 'month' = '2026-07-01'$$,
  $$values ('{"month": "2026-07-01", "due_on": "2026-07-03",
    "currency": "EUR", "expected_cents": 33333}'::jsonb)$$,
  'a reminder tells what is expected, and since when'
);
delete from public.notifications;

-- What was expected on the last day of October is late in November.
update public.accounts set balance_at = '2026-11-20'
where owner_space_id = pg_temp.home();
select private.remind_contributions('2026-11-03');
select is_empty(
  $$select * from pg_temp.reminders() where month = '2026-10-01'$$,
  'a month that just ended waits its two working days');
select private.remind_contributions('2026-11-05');
select results_eq(
  $$select who, month from pg_temp.reminders() where month >= '2026-10-01'$$,
  $$values ('Bob Morel', '2026-10-01')$$,
  'and is asked for in the next one'
);
delete from public.notifications;

-- Nothing is asked any more.
delete from public.transactions;
delete from public.contribution_plans;
insert into public.notifications (user_id, space_id, kind, payload)
values (pg_temp.who('Bob'), pg_temp.home(), 'contribution_missing',
  jsonb_build_object('month', pg_temp.this_month()));
select private.match_contributions(pg_temp.home());
select is_empty('select * from pg_temp.reminders()',
  'a reminder goes away once nothing is asked any more');
select lives_ok('select private.run_daily_notifications()',
  'the reminders are part of what runs each day');

select pg_temp.sign_in('Bob');
set local role authenticated;
select lives_ok(
  $$update public.notification_settings set contribution_reminders = false
    where user_id = '22222222-2222-2222-2222-222222222222'$$,
  'each decides of their own reminders'
);
reset role;

-- ---------------------------------------------------------------------------
-- Leaving and joining
-- ---------------------------------------------------------------------------

insert into public.contribution_plans
select pg_temp.trip(), x.month, 'equal', 90000, 0, 'EUR', 31,
  jsonb_build_object(pg_temp.who('Alice'), 30000, pg_temp.who('Bob'), 30000,
    pg_temp.who('Dan'), 30000)
from (values ((pg_temp.this_month() - interval '2 months')::date),
  (pg_temp.next_month())) as x (month);
select pg_temp.as_user('Dan', format(
  'select public.leave_space(%L)', pg_temp.trip()));
create function pg_temp.trip_shares()
returns table (month date, need bigint, who text, cents bigint)
language sql
as $$
  select p.valid_from, p.need_cents, u.display_name, x.value::bigint
  from public.contribution_plans p
  cross join lateral jsonb_each_text(p.shares) x
  join public.profiles u on u.id::text = x.key
  where p.space_id = pg_temp.trip()
  order by 1, 3;
$$;
select results_eq(
  $$select month, array_agg(who), min(need), max(cents)
    from pg_temp.trip_shares() group by 1 order by 1$$,
  $$select x.month::date, x.who, 90000::bigint, 30000::bigint
    from (values
      (pg_temp.this_month() - interval '2 months',
        array['Alice Martin', 'Bob Morel', 'Dan Roy']),
      (pg_temp.this_month(), array['Alice Martin', 'Bob Morel']),
      (pg_temp.next_month(), array['Alice Martin', 'Bob Morel'])
    ) as x (month, who)$$,
  'who leaves owes nothing more, and the others keep their shares'
);

insert into public.space_members (space_id, user_id)
values (pg_temp.trip(), pg_temp.who('Carol'));
select is(
  (select count(*) from pg_temp.trip_shares() where who = 'Carol Petit'),
  0::bigint,
  'who arrives has no share until the members agree on one'
);

-- An agreement given before a departure.
delete from public.contribution_plans;
select pg_temp.propose('Alice', 'equal', 90000, p_space => pg_temp.trip());
select pg_temp.answer('Bob');
select pg_temp.as_user('Carol', format(
  'select public.leave_space(%L)', pg_temp.trip()));
select results_eq(
  'select who, cents from pg_temp.trip_shares()',
  $$values ('Alice Martin', 30000::bigint), ('Bob Morel', 30000)$$,
  'a plan that waited for who left applies without them'
);
select lives_ok(
  $$delete from public.spaces where id = pg_temp.trip()$$,
  'nothing blocks the end of a space'
);

select * from finish();
rollback;
