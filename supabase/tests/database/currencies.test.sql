-- Several currencies, without conversion: the main currency of a space, what
-- the budgets leave out, transfers, provisions and large expenses.
begin;

create extension if not exists pgtap with schema extensions;

select plan(67);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice has two current accounts in EUR and one in CHF; she shares
-- "Home" and its joint account with Bob and Dan, who trusts all. Carol is
-- outside.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}'),
  ('55555555-5555-5555-5555-555555555555', 'dan@example.com', '{}');

select set_config('test.space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.bob_space', id::text, true) from public.spaces
where personal_owner_id = '22222222-2222-2222-2222-222222222222';
select set_config('test.m',
  date_trunc('month', current_date::timestamp)::date::text, true);

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role, trust_all)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner', false),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member', false),
  ('50000000-0000-0000-0000-000000000001',
   '55555555-5555-5555-5555-555555555555', 'member', true);

select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');

select results_eq(
  $$select main_currency, main_currency_chosen from public.spaces$$,
  $$select 'EUR', false from generate_series(1, 5)$$,
  'a space starts in EUR, which nobody chose'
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
   currency, created_at)
select v.id::uuid, v.space::uuid, '33333333-3333-3333-3333-333333333333',
  v.name, 'checking', v.name, v.currency, now() - interval '10 days'
from (values
  ('a0000000-0000-0000-0000-000000000001', current_setting('test.space'),
   'Main', 'EUR'),
  ('a0000000-0000-0000-0000-000000000002', current_setting('test.space'),
   'Second', 'EUR'),
  ('a0000000-0000-0000-0000-000000000003', current_setting('test.space'),
   'Swiss', 'CHF'),
  ('a0000000-0000-0000-0000-000000000004',
   '50000000-0000-0000-0000-000000000001', 'Joint', 'EUR')
) as v (id, space, name, currency);

-- A transaction the next sync brings, in the currency of its account.
create function pg_temp.bring(
  p_account integer,
  p_label text,
  p_amount bigint,
  p_booked_at date default current_date
)
returns void
language plpgsql
as $$
declare
  account public.accounts;
begin
  select * into account from public.accounts
  where id = ('a0000000-0000-0000-0000-00000000000' || p_account)::uuid;
  perform public.bank_ingest_transactions(
    account.id, null,
    jsonb_build_array(jsonb_build_object(
      'fingerprint', concat_ws('|', p_label, p_booked_at),
      'booked_at', p_booked_at, 'amount_cents', p_amount,
      'currency', account.currency, 'raw_label', p_label,
      'status', 'booked'))
  );
  update public.transactions
  set created_at = current_setting('test.now')::timestamptz
  where created_at = now();
end;
$$;

-- The time goes on by one hour with each sync.
select set_config('test.now', (now() - interval '5 days')::text, true);

create function pg_temp.sync()
returns void
language plpgsql
as $$
begin
  perform set_config('test.now', (
    current_setting('test.now')::timestamptz + interval '30 minutes'
  )::text, true);
  update public.bank_connections
  set last_synced_at = current_setting('test.now')::timestamptz;
  perform public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
  perform set_config('test.now', (
    current_setting('test.now')::timestamptz + interval '30 minutes'
  )::text, true);
end;
$$;

-- The large expenses told since the last call.
create function pg_temp.told()
returns table (who text, label text, amount integer, currency text)
language sql
as $$
  with told as (
    update public.notifications n
    set created_at = n.created_at - interval '1 day'
    where n.created_at = now() and n.kind = 'large_expense'
    returning n.*
  )
  select split_part(u.email, '@', 1), t.payload ->> 'label',
    (t.payload ->> 'amount_cents')::integer, t.payload ->> 'currency'
  from told t
  join auth.users u on u.id = t.user_id
  order by 1, 2;
$$;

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

create function pg_temp.main(p_space_id uuid)
returns table (currency text, chosen boolean)
language sql
as $$
  select s.main_currency, s.main_currency_chosen
  from public.spaces s where s.id = p_space_id;
$$;

update public.notification_settings
set large_expense_cents = 2000
where user_id = '11111111-1111-1111-1111-111111111111';

-- ---------------------------------------------------------------------------
-- The main currency follows the current accounts until somebody chooses
-- ---------------------------------------------------------------------------

select results_eq(
  $$select * from pg_temp.main(current_setting('test.space')::uuid)$$,
  $$values ('EUR', false)$$,
  'two current accounts in EUR against one in CHF: EUR'
);

insert into public.accounts (id, owner_space_id, kind, name, currency)
values
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.bob_space')::uuid, 'checking', 'Bob', 'CHF'),
  ('b0000000-0000-0000-0000-000000000002',
   current_setting('test.bob_space')::uuid, 'savings', 'Dollars', 'USD'),
  ('b0000000-0000-0000-0000-000000000003',
   current_setting('test.bob_space')::uuid, 'savings', 'More', 'USD');
select results_eq(
  $$select * from pg_temp.main(current_setting('test.bob_space')::uuid)$$,
  $$values ('CHF', false)$$,
  'the first current account gives its currency, savings do not count'
);

update public.accounts set currency = 'GBP'
where id = 'b0000000-0000-0000-0000-000000000001';
select results_eq(
  $$select * from pg_temp.main(current_setting('test.bob_space')::uuid)$$,
  $$values ('GBP', false)$$,
  'it follows an account whose currency changes'
);

update public.accounts
set owner_space_id = '50000000-0000-0000-0000-000000000001', currency = 'EUR'
where id = 'b0000000-0000-0000-0000-000000000001';
select results_eq(
  $$select * from pg_temp.main(current_setting('test.bob_space')::uuid)$$,
  $$values ('EUR', false)$$,
  'and goes back to EUR without any current account'
);

insert into public.accounts (id, owner_space_id, kind, name, currency)
values
  ('b0000000-0000-0000-0000-000000000004',
   current_setting('test.bob_space')::uuid, 'checking', 'Euros', 'EUR');
insert into public.accounts (id, owner_space_id, kind, name, currency)
values
  ('b0000000-0000-0000-0000-000000000005',
   current_setting('test.bob_space')::uuid, 'checking', 'Francs', 'CHF');
select results_eq(
  $$select * from pg_temp.main(current_setting('test.bob_space')::uuid)$$,
  $$values ('EUR', false)$$,
  'as many accounts in CHF as in EUR: the main currency stays'
);

insert into public.accounts (id, owner_space_id, kind, name, currency)
values
  ('b0000000-0000-0000-0000-000000000006',
   current_setting('test.bob_space')::uuid, 'checking', 'More francs', 'CHF');
select results_eq(
  $$select * from pg_temp.main(current_setting('test.bob_space')::uuid)$$,
  $$values ('CHF', false)$$,
  'more accounts in CHF: CHF'
);

insert into public.budgets (space_id, category_id, currency)
values (current_setting('test.bob_space')::uuid, null, 'CHF');
delete from public.accounts
where id in ('b0000000-0000-0000-0000-000000000005',
  'b0000000-0000-0000-0000-000000000006');
select results_eq(
  $$select s.main_currency, s.main_currency_chosen, b.currency
    from public.spaces s join public.budgets b on b.space_id = s.id
    where s.id = current_setting('test.bob_space')::uuid$$,
  $$values ('CHF', false, 'CHF')$$,
  'a space that has a budget no longer changes currency by itself'
);
delete from public.budgets
where space_id = current_setting('test.bob_space')::uuid;
delete from public.accounts where id::text like 'b0000000%';

-- ---------------------------------------------------------------------------
-- Transfers: paired by themselves in the same currency only
-- ---------------------------------------------------------------------------

select pg_temp.sync();

select pg_temp.bring(1, 'VIREMENT SUISSE', -10000);
select pg_temp.bring(3, 'VIREMENT RECU', 10000);
select pg_temp.bring(1, 'VERS SECOND', -5000);
select pg_temp.bring(2, 'DE MAIN', 5000);
select pg_temp.bring(1, 'COURSES', -4000);
select pg_temp.bring(3, 'MIGROS', -3000);

select is_empty(
  $$select 1 from public.transactions
    where raw_label in ('VIREMENT SUISSE', 'VIREMENT RECU')
      and transfer_pair_id is not null$$,
  '100 EUR out and 100 CHF in are not the two sides of a transfer'
);

select results_eq(
  $$select t.raw_label, p.raw_label
    from public.transactions t
    join public.transactions p on p.id = t.transfer_pair_id
    order by 1$$,
  $$values ('DE MAIN', 'VERS SECOND'), ('VERS SECOND', 'DE MAIN')$$,
  '50 EUR out and 50 EUR in are'
);

-- ---------------------------------------------------------------------------
-- Large expenses: the limit is in the main currency
-- ---------------------------------------------------------------------------

select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'COURSES', -4000, 'EUR'),
    ('alice', 'VIREMENT SUISSE', -10000, 'EUR')$$,
  'an expense in CHF is not compared with a limit in EUR'
);

-- ---------------------------------------------------------------------------
-- Budgets count the main currency; the rest is told
-- ---------------------------------------------------------------------------

select pg_temp.as_user('alice', format(
  'select public.set_budget(%L, null, 50000)', current_setting('test.space')));

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select results_eq(
  $$select main_currency from public.spaces
    where id = current_setting('test.space')::uuid$$,
  $$values ('EUR')$$,
  'a member reads the main currency with the space'
);

select results_eq(
  $$select currency, amount_cents, spent_cents
    from public.budget_progress(current_setting('test.space')::uuid,
      current_setting('test.m')::date)$$,
  $$values ('EUR', 50000::bigint, 14000::bigint)$$,
  'the budget of the month is in EUR and counts the expenses in EUR'
);

select results_eq(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid, current_setting('test.m')::date)$$,
  $$values ('CHF', 3000::bigint)$$,
  'what was spent in CHF is told as not counted'
);

select is_empty(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid,
      (current_setting('test.m')::date - interval '1 month')::date)$$,
  'nothing for a month without any'
);

select throws_ok(
  $$update public.spaces set main_currency = 'CHF'
    where id = current_setting('test.space')::uuid$$,
  '42501', null, 'a member does not write the main currency directly'
);

select throws_ok(
  $$select public.set_space_currency(
      current_setting('test.space')::uuid, 'chf')$$,
  '22023', null, 'a currency is three capital letters'
);

select lives_ok(
  $$select public.set_space_currency(
      current_setting('test.space')::uuid, 'CHF')$$,
  'a member chooses the main currency of a personal space'
);

select results_eq(
  $$select main_currency, main_currency_chosen from public.spaces
    where id = current_setting('test.space')::uuid$$,
  $$values ('CHF', true)$$,
  'at once'
);

select results_eq(
  $$select currency, amount_cents, spent_cents
    from public.budget_progress(current_setting('test.space')::uuid,
      current_setting('test.m')::date)$$,
  $$values ('CHF', 50000::bigint, 3000::bigint)$$,
  'the budget keeps its amount, is in CHF and counts the expenses in CHF'
);

select results_eq(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid, current_setting('test.m')::date)$$,
  $$values ('EUR', 14000::bigint)$$,
  'what was spent in EUR is now the one not counted'
);

reset role;

insert into public.accounts
  (id, owner_space_id, kind, name, currency)
values
  ('a0000000-0000-0000-0000-000000000005', current_setting('test.space')::uuid,
   'checking', 'Third', 'EUR');
select results_eq(
  $$select * from pg_temp.main(current_setting('test.space')::uuid)$$,
  $$values ('CHF', true)$$,
  'a chosen currency no longer follows the accounts'
);

select pg_temp.bring(3, 'MONTRE', -9000);
select pg_temp.bring(1, 'TELE', -8000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'MONTRE', -9000, 'CHF')$$,
  'the limit of the large expenses follows the main currency'
);

select pg_temp.as_user('alice', format(
  'select public.set_space_currency(%L, null)', current_setting('test.space')));
select results_eq(
  $$select * from pg_temp.main(current_setting('test.space')::uuid)$$,
  $$values ('EUR', false)$$,
  'without a currency, the space follows its accounts again'
);
select results_eq(
  $$select currency from public.budgets
    where space_id = current_setting('test.space')::uuid$$,
  $$values ('EUR')$$,
  'and its budgets with it'
);

-- ---------------------------------------------------------------------------
-- Everything planned changes with the main currency, nothing is converted
-- ---------------------------------------------------------------------------

select pg_temp.as_user('alice', format(
  'select public.set_monthly_savings_goal(%L, 20000)',
  current_setting('test.space')));
select pg_temp.as_user('alice', format(
  'select public.create_provision(%L, %L, 30000, null, %L)',
  current_setting('test.space'), 'Insurance', array[current_date]));
insert into public.savings_goals
  (space_id, kind, name, target_cents, currency, due_on, account_id)
values
  (current_setting('test.space')::uuid, 'project', 'Skiing', 100000, 'CHF',
   current_date + 90, null);

select results_eq(
  $$select g.kind::text, g.currency from public.savings_goals g
    where g.space_id = current_setting('test.space')::uuid order by 1$$,
  $$values ('monthly', 'EUR'), ('project', 'CHF')$$,
  'a goal is created in the main currency'
);

select pg_temp.as_user('alice', format(
  'select public.set_space_currency(%L, %L)',
  current_setting('test.space'), 'CHF'));
select results_eq(
  $$select 'goal', g.currency, g.target_cents from public.savings_goals g
    where g.space_id = current_setting('test.space')::uuid
      and g.kind = 'monthly'
    union all
    select 'provision', p.currency, p.amount_cents from public.provisions p
    where p.space_id = current_setting('test.space')::uuid
    order by 1$$,
  $$values ('goal', 'CHF', 20000::bigint), ('provision', 'CHF', 30000::bigint)$$,
  'the goal of the month and the provisions keep their amounts in CHF'
);
select pg_temp.as_user('alice', format(
  'select public.set_space_currency(%L, %L)',
  current_setting('test.space'), 'EUR'));

-- ---------------------------------------------------------------------------
-- Provisions: paid by themselves in their currency only
-- ---------------------------------------------------------------------------

select pg_temp.bring(3, 'ASSURANCE HELVETIA', -30000);
update public.provisions
set signature = (select signature from public.transactions
                 where raw_label = 'ASSURANCE HELVETIA')
where space_id = current_setting('test.space')::uuid;
select private.match_provisions(current_setting('test.space')::uuid);
select is_empty(
  $$select 1 from public.provision_matches$$,
  'a payment in CHF does not pay a provision in EUR by itself'
);

-- A day away, in the same month: the day after on the first of a month.
select pg_temp.bring(
  1, 'ASSURANCE HELVETIA', -30000,
  case when extract(day from current_date) = 1
    then current_date + 1 else current_date - 1 end
);
update public.provisions
set signature = (
  select t.signature from public.transactions t
  where t.raw_label = 'ASSURANCE HELVETIA' and t.currency = 'EUR')
where space_id = current_setting('test.space')::uuid;
select private.match_provisions(current_setting('test.space')::uuid);
select results_eq(
  $$select t.currency, m.kind::text from public.provision_matches m
    join public.transactions t on t.id = m.transaction_id$$,
  $$values ('EUR', 'auto')$$,
  'the payment in EUR does, even further from the due date'
);

delete from public.provision_matches;
select lives_ok(
  format(
    $$select pg_temp.as_user('alice', %L)$$,
    format(
      'select public.link_provision(%L, %L)',
      (select id from public.transactions
       where raw_label = 'ASSURANCE HELVETIA' and currency = 'CHF'),
      (select id from public.provisions))),
  'a member still links a payment in another currency by hand'
);

set local role authenticated;
select results_eq(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid, current_setting('test.m')::date)$$,
  $$values ('CHF', 42000::bigint)$$,
  'the payment of a provision in another currency is not counted either'
);
reset role;

-- ---------------------------------------------------------------------------
-- A shared space: the main currency is agreed like every shared setting
-- ---------------------------------------------------------------------------

select pg_temp.as_user('alice', format(
  'select public.set_space_currency(%L, %L)',
  '50000000-0000-0000-0000-000000000001', 'CHF'));

select results_eq(
  $$select kind::text, status::text, payload from public.space_requests$$,
  $$values ('main_currency', 'pending',
    '{"currency": "CHF", "chosen": true}'::jsonb)$$,
  'in a shared space the choice is a request'
);
select results_eq(
  $$select * from pg_temp.main('50000000-0000-0000-0000-000000000001')$$,
  $$values ('EUR', false)$$,
  'that changes nothing while a member has not agreed'
);
select results_eq(
  $$select split_part(u.email, '@', 1), n.payload ->> 'request_kind'
    from public.notifications n
    join auth.users u on u.id = n.user_id
    where n.kind = 'change_request'$$,
  $$values ('bob', 'main_currency')$$,
  'the member who has to answer is told'
);

select pg_temp.as_user('bob', format(
  'select public.respond_to_request(%L, true)', r.id))
from public.space_requests r;
select results_eq(
  $$select * from pg_temp.main('50000000-0000-0000-0000-000000000001')$$,
  $$values ('CHF', true)$$,
  'once everybody agreed the space is in CHF'
);
select results_eq(
  $$select status::text, previous from public.space_requests$$,
  $$values ('applied', '{"currency": "EUR", "chosen": false}'::jsonb)$$,
  'the request remembers what it replaced'
);

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);
select results_eq(
  $$select main_currency from public.spaces
    where id = '50000000-0000-0000-0000-000000000001'$$,
  $$values ('CHF')$$,
  'every member reads it'
);
select is_empty(
  $$select 1 from public.spaces
    where id = current_setting('test.space')::uuid$$,
  'and not the one of the personal space of another member'
);
reset role;

select pg_temp.as_user('dan', format(
  'select public.revert_request(%L)', r.id))
from public.space_requests r;
select results_eq(
  $$select * from pg_temp.main('50000000-0000-0000-0000-000000000001')$$,
  $$values ('EUR', false)$$,
  'a member the change did without undoes it: the space follows its accounts'
);

-- Undoing gives back what was there, and not what the accounts would give now:
-- the space planned something in EUR, then got more accounts in CHF.
insert into public.budgets (space_id, category_id, currency)
values ('50000000-0000-0000-0000-000000000001', null, 'EUR');
insert into public.savings_goals
  (space_id, kind, name, target_cents, currency, due_on)
values
  ('50000000-0000-0000-0000-000000000001', 'project', 'Boat', 100000, 'EUR',
   current_date + 90),
  ('50000000-0000-0000-0000-000000000001', 'project', 'Fjords', 100000, 'NOK',
   current_date + 90);
insert into public.accounts (id, owner_space_id, kind, name, currency)
select v.id::uuid, '50000000-0000-0000-0000-000000000001', 'checking', v.name,
  'CHF'
from (values
  ('b0000000-0000-0000-0000-000000000011', 'Francs'),
  ('b0000000-0000-0000-0000-000000000012', 'More francs')
) as v (id, name);

-- Everybody agrees on a currency, then Dan undoes the change.
create function pg_temp.agree(p_currency text)
returns void
language plpgsql
as $$
begin
  perform pg_temp.as_user('alice', format(
    'select public.set_space_currency(%L, %L)',
    '50000000-0000-0000-0000-000000000001', p_currency));
  perform pg_temp.as_user('bob', format(
    'select public.respond_to_request(%L, true)', r.id))
  from public.space_requests r where r.status = 'pending';
end;
$$;
create function pg_temp.undo()
returns void
language sql
as $$
  select pg_temp.as_user('dan', format(
    'select public.revert_request(%L)', r.id))
  from public.space_requests r
  where r.status = 'applied' and r.kind = 'main_currency'
  order by r.created_at desc, r.decided_at desc
  limit 1;
$$;
-- The main currency of the shared space, and the one of its budget.
create function pg_temp.home()
returns table (currency text, chosen boolean, budget text)
language sql
as $$
  select s.main_currency, s.main_currency_chosen, b.currency
  from public.spaces s
  join public.budgets b on b.space_id = s.id
  where s.id = '50000000-0000-0000-0000-000000000001'
$$;

select pg_temp.agree('USD');
select results_eq(
  'select * from pg_temp.home()', $$values ('USD', true, 'USD')$$,
  'a space that planned in EUR chooses USD'
);
select pg_temp.undo();
select results_eq(
  'select * from pg_temp.home()', $$values ('EUR', false, 'EUR')$$,
  'undoing gives EUR back, even with more accounts in CHF'
);

select results_eq(
  $$select name, currency from public.savings_goals
    where space_id = '50000000-0000-0000-0000-000000000001' order by 1$$,
  $$values ('Boat', 'EUR'), ('Fjords', 'NOK')$$,
  'and the projects never changed theirs'
);
select pg_temp.agree('NOK');
select pg_temp.undo();
select results_eq(
  $$select name, currency from public.savings_goals
    where space_id = '50000000-0000-0000-0000-000000000001' order by 1$$,
  $$values ('Boat', 'EUR'), ('Fjords', 'NOK')$$,
  'nor when one was already in the currency tried'
);
select pg_temp.as_user('alice', format(
  'select public.update_project(%L, %L, 100000, %L)', g.id, 'Fjords',
  current_date + 100))
from public.savings_goals g where g.name = 'Fjords';
select results_eq(
  $$select currency, due_on from public.savings_goals where name = 'Fjords'$$,
  $$select 'NOK', current_date + 100$$,
  'nor when a member edits it'
);

select pg_temp.agree(null);
select results_eq(
  'select * from pg_temp.home()', $$values ('CHF', false, 'CHF')$$,
  'following the accounts gives the currency of most of them'
);
select pg_temp.undo();
select results_eq(
  'select * from pg_temp.home()', $$values ('EUR', false, 'EUR')$$,
  'which is undone too'
);

select pg_temp.agree('GBP');
update public.space_requests set status = 'reverted'
where status = 'applied';
select pg_temp.agree('USD');
select pg_temp.undo();
select results_eq(
  'select * from pg_temp.home()', $$values ('GBP', true, 'GBP')$$,
  'undoing gives back a currency that was chosen, still chosen'
);

delete from public.space_requests;
delete from public.savings_goals
where space_id = '50000000-0000-0000-0000-000000000001';
delete from public.budgets
where space_id = '50000000-0000-0000-0000-000000000001';
delete from public.accounts where id::text like 'b0000000%';
update public.spaces set main_currency = 'EUR', main_currency_chosen = false
where id = '50000000-0000-0000-0000-000000000001';

-- A plan agreed after the space changed currency is in the new one.
select pg_temp.as_user('alice', format(
  'select public.propose_contributions(%L, %L, 100000, 5)',
  '50000000-0000-0000-0000-000000000001', 'equal'));
select pg_temp.as_user('alice', format(
  'select public.set_space_currency(%L, %L)',
  '50000000-0000-0000-0000-000000000001', 'USD'));
select pg_temp.as_user('bob', format(
  'select public.respond_to_request(%L, true)', r.id))
from public.space_requests r
where r.status = 'pending' and r.kind = 'main_currency';
select pg_temp.as_user('bob', format(
  'select public.respond_to_request(%L, true)', r.id))
from public.space_requests r
where r.status = 'pending' and r.kind = 'contribution_plan';
select results_eq(
  $$select r.payload ->> 'currency', p.currency, p.need_cents
    from public.contribution_plans p
    join public.space_requests r
      on r.space_id = p.space_id and r.kind = 'contribution_plan'$$,
  $$values ('EUR', 'USD', 100000::bigint)$$,
  'contributions proposed in EUR and agreed in a space now in USD are in USD'
);

-- ---------------------------------------------------------------------------
-- Contributions: what arrives in another currency pays no share, and is told
-- ---------------------------------------------------------------------------

update public.contribution_plans
set valid_from = current_setting('test.m')::date;
insert into public.accounts (id, owner_space_id, kind, name, currency)
values ('a0000000-0000-0000-0000-000000000006',
  '50000000-0000-0000-0000-000000000001', 'checking', 'Dollars', 'USD');

-- What a member was asked and paid this month.
create function pg_temp.paid(p_name text)
returns table (currency text, asked boolean, received bigint, extra bigint,
  arrived boolean)
language sql
as $$
  select x.currency, x.expected_cents > 33000, x.received_cents,
    x.extra_cents, x.arrived_on is not null
  from private.contribution_months_at(
    '50000000-0000-0000-0000-000000000001', current_date) x
  join auth.users u on u.id = x.user_id
  where u.email = p_name || '@example.com'
    and x.month = current_setting('test.m')::date
$$;
-- What Alice reads of the transfers.
create function pg_temp.transfers()
returns table (currency text, status text, who text, month date)
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111"}', true);
  return query
    select t.currency, x.status, split_part(u.email, '@', 1), x.month
    from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001') x
    join public.transactions t on t.id = x.transaction_id
    left join auth.users u on u.id = x.user_id
    order by 1, 2, 3;
end;
$$;

select pg_temp.bring(4, 'VIREMENT SALAIRE', 80000,
  current_setting('test.m')::date);
select pg_temp.as_user('alice', format(
  'select public.set_contribution(%L, %L)', t.id,
  '11111111-1111-1111-1111-111111111111'))
from public.transactions t where t.raw_label = 'VIREMENT SALAIRE';
select results_eq(
  $$select * from pg_temp.paid('alice')$$,
  $$values ('USD', true, 0::bigint, 0::bigint, false)$$,
  '800 EUR do not pay a share in USD'
);
select results_eq(
  'select * from pg_temp.transfers()',
  $$select 'EUR', 'uncounted', 'alice', current_setting('test.m')::date$$,
  'they are told as not counted, with who sent them and when'
);

select pg_temp.bring(4, 'VIREMENT SALAIRE', 5000,
  current_setting('test.m')::date + 1);
select is(
  (select count(*)::integer from pg_temp.transfers()
   where status = 'uncounted' and who = 'alice'),
  2, 'the next ones with the same label are recognized and told too'
);

select pg_temp.bring(4, 'VERSEMENT', 33333,
  current_setting('test.m')::date + 4);
select is_empty(
  $$select 1 from public.contributions c
    join public.transactions t on t.id = c.transaction_id
    where t.raw_label = 'VERSEMENT'$$,
  '333.33 EUR are not taken for a share of 333.33 USD'
);

select pg_temp.bring(6, 'VIREMENT DOLLARS', 40000,
  current_setting('test.m')::date);
select pg_temp.as_user('alice', format(
  'select public.set_contribution(%L, %L)', t.id,
  '11111111-1111-1111-1111-111111111111'))
from public.transactions t where t.raw_label = 'VIREMENT DOLLARS';
select results_eq(
  $$select * from pg_temp.paid('alice')$$,
  $$values ('USD', true, 40000::bigint, 0::bigint, true)$$,
  'a transfer in USD does'
);

-- Another main currency: what was asked and paid this month stays, the next
-- months are asked in the new one. Undoing it gives USD back.
create function pg_temp.asked()
returns table (month date, currency text)
language sql
as $$
  select distinct x.month, x.currency
  from private.contribution_months_at(
    '50000000-0000-0000-0000-000000000001', current_date) x
  where x.month >= current_setting('test.m')::date
  order by 1
$$;
select set_config('test.next',
  (current_setting('test.m')::date + interval '1 month')::date::text, true);

update public.spaces set main_currency = 'CHF'
where id = '50000000-0000-0000-0000-000000000001';
select results_eq(
  $$select * from pg_temp.paid('alice')$$,
  $$values ('USD', true, 40000::bigint, 0::bigint, true)$$,
  'a share that was paid stays paid when the space changes currency'
);
select results_eq(
  'select * from pg_temp.asked()',
  $$values (current_setting('test.m')::date, 'USD'),
    (current_setting('test.next')::date, 'CHF')$$,
  'the next month is asked in the new currency'
);
select is_empty(
  $$select 1 from private.contribution_months_at(
      '50000000-0000-0000-0000-000000000001',
      (current_setting('test.next')::date - 1)) x
    join auth.users u on u.id = x.user_id
    where u.email = 'alice@example.com' and x.is_late
      and x.month = current_setting('test.m')::date$$,
  'and nobody who paid is late'
);
select private.set_contribution_plan_now(
  '50000000-0000-0000-0000-000000000001', jsonb_build_object(
    'mode', 'equal', 'need_cents', 90000, 'computed_cents', 0, 'due_day', 28,
    'shares', p.shares))
from public.contribution_plans p
where p.valid_from = current_setting('test.m')::date;
select results_eq(
  'select * from pg_temp.asked()',
  $$values (current_setting('test.m')::date, 'USD'),
    (current_setting('test.next')::date, 'CHF')$$,
  'a plan agreed since waits for the next month too'
);
update public.spaces set main_currency = 'USD'
where id = '50000000-0000-0000-0000-000000000001';
select results_eq(
  'select * from pg_temp.asked()',
  $$values (current_setting('test.m')::date, 'USD'),
    (current_setting('test.next')::date, 'USD')$$,
  'going back leaves every month in the first currency'
);

-- Before the plan, a month where money only came in another currency.
delete from public.contribution_plans;
delete from public.transactions where raw_label = 'VIREMENT DOLLARS';
select results_eq(
  $$select * from pg_temp.paid('alice')$$,
  $$values ('USD', null::boolean, 0::bigint, 0::bigint, false)$$,
  'a month with nothing but another currency is told as well'
);

-- ---------------------------------------------------------------------------
-- Outside
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

select is_empty(
  $$select main_currency from public.spaces
    where id in (current_setting('test.space')::uuid,
      '50000000-0000-0000-0000-000000000001')$$,
  'somebody outside does not read the main currency of a space'
);
select is_empty(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid, current_setting('test.m')::date)$$,
  'nor what its budgets leave out'
);
select throws_ok(
  $$select public.set_space_currency(
      current_setting('test.space')::uuid, 'CHF')$$,
  '42501', null, 'nor chooses the currency of a personal space'
);
select throws_ok(
  $$select public.set_space_currency(
      '50000000-0000-0000-0000-000000000001', 'CHF')$$,
  '42501', null, 'or of a shared space'
);
select throws_ok(
  $$select private.set_space_currency_now(
      current_setting('test.space')::uuid, 'CHF', true)$$,
  '42501', null, 'nor reaches what applies it'
);

set local role anon;

select throws_ok(
  $$select main_currency from public.spaces$$,
  '42501', null, 'anon does not read the spaces'
);
select throws_ok(
  $$select * from public.uncounted_spending(
      current_setting('test.space')::uuid, current_date)$$,
  '42501', null, 'nor what the budgets leave out'
);
select throws_ok(
  $$select public.set_space_currency(
      current_setting('test.space')::uuid, 'CHF')$$,
  '42501', null, 'nor chooses a currency'
);

select * from finish();
rollback;
