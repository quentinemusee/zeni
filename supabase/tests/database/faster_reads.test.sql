-- Faster reads: the lists, the join and the one-pass functions answer what
-- the rules they stand for answer, for every member.
begin;

create extension if not exists pgtap with schema extensions;

select plan(68);

-- ---------------------------------------------------------------------------
-- Fixtures. Alice's budget month starts on the 10th. She has Main (euros),
-- Dollars, Savings and a card; she shows Main and the card in full to Home
-- (with Bob) and to Trip (with Dan), and the balance of Savings to Home.
-- Carol is with nobody. M is the current calendar month.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}'),
  ('55555555-5555-5555-5555-555555555555', 'dan@example.com', '{}');

select set_config('test.alice_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.bob_space', id::text, true) from public.spaces
where personal_owner_id = '22222222-2222-2222-2222-222222222222';
select set_config(
  'test.m', date_trunc('month', current_date::timestamp)::date::text, true
);

update public.spaces set budget_month_start_day = 10
where id = current_setting('test.alice_space')::uuid;

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home'), ('50000000-0000-0000-0000-000000000002', 'shared', 'Trip');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'owner'), ('50000000-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'member'),
  ('50000000-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'owner'), ('50000000-0000-0000-0000-000000000002', '55555555-5555-5555-5555-555555555555', 'member');

insert into public.accounts
  (id, owner_space_id, kind, name, currency, is_card)
values
  ('a0000000-0000-0000-0000-000000000001',
   current_setting('test.alice_space')::uuid, 'checking', 'Main', 'EUR', false),
  ('a0000000-0000-0000-0000-000000000002',
   current_setting('test.alice_space')::uuid, 'checking', 'Dollars', 'USD',
   false),
  ('a0000000-0000-0000-0000-000000000003',
   current_setting('test.alice_space')::uuid, 'savings', 'Savings', 'EUR',
   false),
  ('a0000000-0000-0000-0000-000000000004',
   current_setting('test.alice_space')::uuid, 'checking', 'Card', 'EUR', true),
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.bob_space')::uuid, 'checking', 'Bob', 'EUR', false);

insert into public.account_visibilities (account_id, space_id, level)
values
  ('a0000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'full'),
  ('a0000000-0000-0000-0000-000000000004', '50000000-0000-0000-0000-000000000001', 'full'),
  ('a0000000-0000-0000-0000-000000000003', '50000000-0000-0000-0000-000000000001', 'balance'),
  ('a0000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000002', 'full');

-- Lines over seven months: none in the budget month that starts three
-- months ago, dollars in two of them, a transfer to Savings, a card line
-- that repeats a line of Main, a line that pays a provision, and an expense
-- of each of Alice and Bob shared in Home.
create temporary table lines (
  no integer primary key,
  account text not null,
  months_ago integer not null,
  day integer not null,
  amount_cents bigint not null,
  category text not null,
  shared boolean not null default false
);
insert into lines (no, account, months_ago, day, amount_cents, category)
values
  (1, 'a1', 6, 12, -3000, 'groceries'),
  (2, 'a1', 5, 5, -1000, 'groceries'),
  (3, 'a1', 5, 20, 200000, 'income'),
  (4, 'a2', 6, 13, -5000, 'groceries'),
  (5, 'a1', 2, 15, -4000, 'restaurants'),
  (6, 'a1', 2, 15, -2500, 'uncategorized'),
  (7, 'a1', 2, 16, 700, 'uncategorized'),
  (8, 'a2', 2, 15, 30000, 'income'),
  (9, 'a4', 2, 16, -4000, 'restaurants'),
  (10, 'a4', 2, 17, -1200, 'groceries'),
  (11, 'a1', 1, 11, -20000, 'transfer'),
  (12, 'a3', 1, 11, 20000, 'transfer'),
  (13, 'a1', 1, 12, -6000, 'restaurants'),
  (14, 'a1', 1, 13, -5000, 'groceries'),
  (15, 'a1', 0, 1, -900, 'groceries'),
  (16, 'a1', 0, 10, -800, 'groceries'),
  (17, 'b1', 2, 15, -7000, 'groceries'),
  (18, 'b1', 1, 3, -1000, 'groceries');
update lines set shared = true where no in (14, 17);

insert into public.transactions
  (id, account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
select ('e0000000-0000-0000-0000-' || lpad(l.no::text, 12, '0'))::uuid, a.id,
  'line-' || l.no,
  (current_setting('test.m')::date - make_interval(months => l.months_ago))::date
    + l.day - 1,
  l.amount_cents, a.currency, 'LINE ' || l.no, 'booked'
from lines l
join public.accounts a
  on a.id = (left(l.account, 1) || '0000000-0000-0000-0000-00000000000'
    || right(l.account, 1))::uuid;

update public.transactions
set transfer_pair_id = 'e0000000-0000-0000-0000-000000000012'
where id = 'e0000000-0000-0000-0000-000000000011';
update public.transactions
set transfer_pair_id = 'e0000000-0000-0000-0000-000000000011'
where id = 'e0000000-0000-0000-0000-000000000012';
update public.transactions
set mirror_of = 'e0000000-0000-0000-0000-000000000005'
where id = 'e0000000-0000-0000-0000-000000000009';

insert into public.transaction_splits
  (transaction_id, category_id, amount_cents, space_id, source)
select t.id, c.id, t.amount_cents, c.space_id, 'manual'
from lines l
join public.transactions t on t.fingerprint = 'line-' || l.no
join public.accounts a on a.id = t.account_id
join public.categories c
  on c.space_id = case when l.shared then '50000000-0000-0000-0000-000000000001' else a.owner_space_id end
  and l.category in (c.name_key, c.system_kind::text);

insert into public.shared_expenses
  (transaction_id, space_id, amount_cents, payer_id, balanced)
values
  ('e0000000-0000-0000-0000-000000000014', '50000000-0000-0000-0000-000000000001', -5000, '11111111-1111-1111-1111-111111111111', true),
  ('e0000000-0000-0000-0000-000000000017', '50000000-0000-0000-0000-000000000001', -7000, '22222222-2222-2222-2222-222222222222', true);

-- A provision of Alice due last month, paid by line 13, and one of Home due
-- in two months.
insert into public.provisions
  (id, space_id, name, amount_cents, currency, category_id, starts_on)
select v.id::uuid, v.space_id::uuid, v.name, v.amount_cents, 'EUR',
  (select c.id from public.categories c
   where c.space_id = v.space_id::uuid and c.name_key = 'restaurants'),
  (current_setting('test.m')::date - interval '7 months')::date
from (values
  ('d0000000-0000-0000-0000-000000000001', current_setting('test.alice_space'),
   'Insurance', 6000),
  ('d0000000-0000-0000-0000-000000000002', '50000000-0000-0000-0000-000000000001', 'Holidays', 12000)
) as v (id, space_id, name, amount_cents);
insert into public.provision_due_dates (provision_id, due_month, due_day)
values
  ('d0000000-0000-0000-0000-000000000001',
   extract(month from current_setting('test.m')::date - interval '1 month'), 12),
  ('d0000000-0000-0000-0000-000000000002',
   extract(month from current_setting('test.m')::date + interval '2 months'), 5);
insert into public.provision_matches (transaction_id, provision_id, due_on, kind)
values (
  'e0000000-0000-0000-0000-000000000013',
  'd0000000-0000-0000-0000-000000000001',
  (current_setting('test.m')::date - interval '1 month')::date + 11, 'auto'
);

-- Budgets: Alice's whole month (carried, then not, then carried again), her
-- groceries (ended last month, set again this month), the whole month of
-- Home.
insert into public.budgets (id, space_id, category_id, currency)
values
  ('c0000000-0000-0000-0000-000000000001',
   current_setting('test.alice_space')::uuid, null, 'EUR'),
  ('c0000000-0000-0000-0000-000000000002',
   current_setting('test.alice_space')::uuid,
   (select id from public.categories
    where space_id = current_setting('test.alice_space')::uuid
      and name_key = 'groceries'),
   'EUR'),
  ('c0000000-0000-0000-0000-000000000003', '50000000-0000-0000-0000-000000000001', null, 'EUR');
insert into public.budget_versions (budget_id, valid_from, amount_cents, rollover)
select v.id::uuid,
  (current_setting('test.m')::date - make_interval(months => v.months_ago))::date,
  v.amount_cents, v.rollover
from (values
  ('c0000000-0000-0000-0000-000000000001', 6, 10000, true),
  ('c0000000-0000-0000-0000-000000000001', 3, 8000, false),
  ('c0000000-0000-0000-0000-000000000001', 2, 9000, true),
  ('c0000000-0000-0000-0000-000000000002', 5, 5000, true),
  ('c0000000-0000-0000-0000-000000000002', 1, null, false),
  ('c0000000-0000-0000-0000-000000000002', 0, 4000, true),
  ('c0000000-0000-0000-0000-000000000003', 3, 20000, true)
) as v (id, months_ago, amount_cents, rollover);

-- ---------------------------------------------------------------------------
-- The rules as they were written before, for whoever auth.uid() is
-- ---------------------------------------------------------------------------

create function pg_temp.become(p_name text)
returns void
language sql
security definer
as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', u.id, 'role', 'authenticated')::text, true)
  from auth.users u where u.email = p_name || '@example.com';
$$;

create function pg_temp.old_accounts()
returns setof uuid
language sql
security definer
as $$
  select a.id from public.accounts a
  where public.is_space_member(a.owner_space_id)
    or public.account_shared_level(a.id) is not null
  order by a.id;
$$;

create function pg_temp.old_transactions()
returns setof uuid
language sql
security definer
as $$
  select t.id from public.transactions t
  where (
      public.can_see_account(t.account_id)
      and (t.mirror_of is null or public.is_account_member(t.account_id))
    )
    or public.sees_shared_expense(t.id)
  order by t.id;
$$;

create function pg_temp.old_splits()
returns setof uuid
language sql
security definer
as $$
  select s.id from public.transaction_splits s
  where public.can_see_transaction(s.transaction_id)
    or (
      public.is_space_member(s.space_id)
      and public.sees_shared_expense(s.transaction_id)
    )
  order by s.id;
$$;

create function pg_temp.old_categories()
returns setof uuid
language sql
security definer
as $$
  select c.id from public.categories c
  where public.is_space_member(c.space_id)
    or (
      public.sees_space_details(c.space_id)
      and public.names_shown_transaction(c.id)
    )
  order by c.id;
$$;

create function pg_temp.old_shared_expenses()
returns setof uuid
language sql
security definer
as $$
  select e.transaction_id from public.shared_expenses e
  where public.is_space_member(e.space_id)
  order by e.transaction_id;
$$;

create function pg_temp.old_links()
returns table (
  id uuid,
  is_mirror boolean,
  readable boolean,
  visible_pair_id uuid,
  shown_as_transfer boolean
)
language sql
security definer
as $$
  select t.id, public.is_card_mirror(t.id), public.can_see_transaction(t.id),
    public.visible_transfer_pair(t.id), public.shown_as_transfer(t.id)
  from public.transactions t
  where t.id in (select pg_temp.old_transactions())
  order by t.id;
$$;

-- `budget_progress` as it was: one reading of the flows per budget and per
-- month.
create function pg_temp.old_budget_progress(p_space_id uuid, p_month date)
returns table (
  budget_id uuid,
  category_id uuid,
  currency text,
  amount_cents bigint,
  rollover boolean,
  carried_cents bigint,
  available_cents bigint,
  spent_cents bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
#variable_conflict use_column
declare
  target_month date := date_trunc('month', p_month::timestamp)::date;
  start_day integer;
  budget record;
  cursor_month date;
  version_amount bigint;
  version_rollover boolean;
  month_spent bigint;
  carry bigint;
begin
  select s.budget_month_start_day into start_day
  from public.spaces s where s.id = p_space_id;
  if not found then
    return;
  end if;

  for budget in
    select b.id, b.category_id, b.currency
    from public.budgets b
    where b.space_id = p_space_id
    order by b.created_at, b.id
  loop
    carry := 0;
    select min(v.valid_from) into cursor_month
    from public.budget_versions v where v.budget_id = budget.id;

    while cursor_month is not null and cursor_month <= target_month loop
      select v.amount_cents, v.rollover into version_amount, version_rollover
      from public.budget_versions v
      where v.budget_id = budget.id and v.valid_from <= cursor_month
      order by v.valid_from desc
      limit 1;

      if version_amount is null then
        carry := 0;
      else
        select coalesce(-sum(f.amount_cents), 0) into month_spent
        from public.v_budget_flows f
        where f.space_id = p_space_id
          and f.flow = 'expense'
          and f.provision_id is null
          and f.currency = budget.currency
          and f.booked_at
            between public.budget_month_start(cursor_month, start_day)
            and public.budget_month_start(
              (cursor_month + interval '1 month')::date, start_day) - 1
          and (
            budget.category_id is null
            or budget.category_id in (f.category_id, f.top_category_id)
          );

        month_spent := month_spent + coalesce((
          select sum(x.share_cents)
          from public.provision_shares(p_space_id, cursor_month) x
          where x.currency = budget.currency
            and (
              budget.category_id is null
              or budget.category_id in (x.category_id, x.top_category_id)
            )
        ), 0);

        if cursor_month = target_month then
          budget_id := budget.id;
          category_id := budget.category_id;
          currency := budget.currency;
          amount_cents := version_amount;
          rollover := version_rollover;
          carried_cents := carry;
          available_cents := version_amount + carry;
          spent_cents := month_spent;
          return next;
        elsif version_rollover then
          carry := version_amount + carry - month_spent;
        else
          carry := 0;
        end if;
      end if;

      cursor_month := (cursor_month + interval '1 month')::date;
    end loop;
  end loop;
end;
$$;

grant execute on all functions in schema pg_temp to authenticated;

reset role;
select pg_temp.become('alice');
set local role authenticated;

select results_eq(
  $$select id from public.accounts order by 1$$,
  $$select * from pg_temp.old_accounts()$$,
  'alice reads the accounts the rules give'
);

select results_eq(
  $$select id from public.transactions order by 1$$,
  $$select * from pg_temp.old_transactions()$$,
  'alice reads the transactions the rules give'
);

select results_eq(
  $$select id from public.transaction_splits order by 1$$,
  $$select * from pg_temp.old_splits()$$,
  'alice reads the parts the rules give'
);

select results_eq(
  $$select id from public.categories order by 1$$,
  $$select * from pg_temp.old_categories()$$,
  'alice reads the categories the rules give'
);

select results_eq(
  $$select transaction_id from public.shared_expenses order by 1$$,
  $$select * from pg_temp.old_shared_expenses()$$,
  'alice reads the shared expenses the rules give'
);

select results_eq(
  $$select id, is_mirror, readable, visible_pair_id, shown_as_transfer
    from public.v_transaction_links order by id$$,
  $$select * from pg_temp.old_links()$$,
  'and the links of the transactions, as the functions tell them'
);

reset role;
select pg_temp.become('bob');
set local role authenticated;

select results_eq(
  $$select id from public.accounts order by 1$$,
  $$select * from pg_temp.old_accounts()$$,
  'bob reads the accounts the rules give'
);

select results_eq(
  $$select id from public.transactions order by 1$$,
  $$select * from pg_temp.old_transactions()$$,
  'bob reads the transactions the rules give'
);

select results_eq(
  $$select id from public.transaction_splits order by 1$$,
  $$select * from pg_temp.old_splits()$$,
  'bob reads the parts the rules give'
);

select results_eq(
  $$select id from public.categories order by 1$$,
  $$select * from pg_temp.old_categories()$$,
  'bob reads the categories the rules give'
);

select results_eq(
  $$select transaction_id from public.shared_expenses order by 1$$,
  $$select * from pg_temp.old_shared_expenses()$$,
  'bob reads the shared expenses the rules give'
);

select results_eq(
  $$select id, is_mirror, readable, visible_pair_id, shown_as_transfer
    from public.v_transaction_links order by id$$,
  $$select * from pg_temp.old_links()$$,
  'and the links of the transactions, as the functions tell them'
);

reset role;
select pg_temp.become('carol');
set local role authenticated;

select results_eq(
  $$select id from public.accounts order by 1$$,
  $$select * from pg_temp.old_accounts()$$,
  'carol reads the accounts the rules give'
);

select results_eq(
  $$select id from public.transactions order by 1$$,
  $$select * from pg_temp.old_transactions()$$,
  'carol reads the transactions the rules give'
);

select results_eq(
  $$select id from public.transaction_splits order by 1$$,
  $$select * from pg_temp.old_splits()$$,
  'carol reads the parts the rules give'
);

select results_eq(
  $$select id from public.categories order by 1$$,
  $$select * from pg_temp.old_categories()$$,
  'carol reads the categories the rules give'
);

select results_eq(
  $$select transaction_id from public.shared_expenses order by 1$$,
  $$select * from pg_temp.old_shared_expenses()$$,
  'carol reads the shared expenses the rules give'
);

select results_eq(
  $$select id, is_mirror, readable, visible_pair_id, shown_as_transfer
    from public.v_transaction_links order by id$$,
  $$select * from pg_temp.old_links()$$,
  'and the links of the transactions, as the functions tell them'
);

reset role;
select pg_temp.become('dan');
set local role authenticated;

select results_eq(
  $$select id from public.accounts order by 1$$,
  $$select * from pg_temp.old_accounts()$$,
  'dan reads the accounts the rules give'
);

select results_eq(
  $$select id from public.transactions order by 1$$,
  $$select * from pg_temp.old_transactions()$$,
  'dan reads the transactions the rules give'
);

select results_eq(
  $$select id from public.transaction_splits order by 1$$,
  $$select * from pg_temp.old_splits()$$,
  'dan reads the parts the rules give'
);

select results_eq(
  $$select id from public.categories order by 1$$,
  $$select * from pg_temp.old_categories()$$,
  'dan reads the categories the rules give'
);

select results_eq(
  $$select transaction_id from public.shared_expenses order by 1$$,
  $$select * from pg_temp.old_shared_expenses()$$,
  'dan reads the shared expenses the rules give'
);

select results_eq(
  $$select id, is_mirror, readable, visible_pair_id, shown_as_transfer
    from public.v_transaction_links order by id$$,
  $$select * from pg_temp.old_links()$$,
  'and the links of the transactions, as the functions tell them'
);

-- What the fixtures are there for: each case exists.
reset role;
select pg_temp.become('bob');
set local role authenticated;

select results_eq(
  $$select right(id::text, 2), is_mirror, visible_pair_id is not null,
      shown_as_transfer
    from public.v_transaction_links
    where right(id::text, 2) in ('05', '11', '14', '17') order by id$$,
  $$values ('05', false, false, false), ('11', false, false, true),
    ('14', false, false, false), ('17', false, false, false)$$,
  'Bob reads the lines of Main, not the leg of the transfer in Savings'
);

select is(
  (select count(*)::int from public.v_transaction_links
   where right(id::text, 2) in ('09', '12', '04')),
  0,
  'nor the card line that repeats one, nor what Alice keeps to herself'
);

reset role;
select pg_temp.become('alice');
set local role authenticated;

select results_eq(
  $$select right(id::text, 2), is_mirror, right(visible_pair_id::text, 2)
    from public.v_transaction_links
    where right(id::text, 2) in ('09', '11', '17') order by id$$,
  $$values ('09', true, null), ('11', false, '12'), ('17', false, null)$$,
  'Alice reads her card line as a repeat, both legs of her transfer, and '
  'the expense Bob shares'
);

select is(
  (select count(*)::int from public.v_transactions) ,
  (select count(*)::int from public.transactions) - 1,
  'the list leaves the repeated card line out, and nothing else'
);

-- ---------------------------------------------------------------------------
-- Several months in one pass
-- ---------------------------------------------------------------------------

reset role;
select pg_temp.become('alice');
set local role authenticated;

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date + interval '2 months')::date, 12)$$,
  $$select m.month::date, s.currency, s.income_cents, s.spent_cents,
      s.saved_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '2 months',
      interval '1 month') as m(month)
    cross join lateral public.month_summary(current_setting('test.alice_space')::uuid, m.month::date) s
    order by m.month, s.currency$$,
  'Alices months are the summary of each of them'
);

select results_eq(
  $$select month, provision_id, category_id, top_category_id, currency,
      share_cents
    from public.provision_shares_between(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '9 months')::date,
      (current_setting('test.m')::date + interval '30 months')::date)
    order by month, provision_id$$,
  $$select m.month::date, x.provision_id, x.category_id, x.top_category_id,
      x.currency, x.share_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '30 months',
      interval '1 month') as m(month)
    cross join lateral public.provision_shares(current_setting('test.alice_space')::uuid, m.month::date) x
    order by m.month, x.provision_id$$,
  'and the shares of the provisions are those of each month'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  'the budgets, 0 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  'the budgets, 1 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  'the budgets, 2 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  'the budgets, 3 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  'the budgets, 5 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  'the budgets, 7 months ago, are what one reading per month gave'
);

reset role;
select pg_temp.become('alice');
set local role authenticated;

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date + interval '2 months')::date, 12)$$,
  $$select m.month::date, s.currency, s.income_cents, s.spent_cents,
      s.saved_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '2 months',
      interval '1 month') as m(month)
    cross join lateral public.month_summary('50000000-0000-0000-0000-000000000001'::uuid, m.month::date) s
    order by m.month, s.currency$$,
  'the months of Home for Alice are the summary of each of them'
);

select results_eq(
  $$select month, provision_id, category_id, top_category_id, currency,
      share_cents
    from public.provision_shares_between('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '9 months')::date,
      (current_setting('test.m')::date + interval '30 months')::date)
    order by month, provision_id$$,
  $$select m.month::date, x.provision_id, x.category_id, x.top_category_id,
      x.currency, x.share_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '30 months',
      interval '1 month') as m(month)
    cross join lateral public.provision_shares('50000000-0000-0000-0000-000000000001'::uuid, m.month::date) x
    order by m.month, x.provision_id$$,
  'and the shares of the provisions are those of each month'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  'the budgets, 0 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  'the budgets, 1 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  'the budgets, 2 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  'the budgets, 3 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  'the budgets, 5 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  'the budgets, 7 months ago, are what one reading per month gave'
);

reset role;
select pg_temp.become('bob');
set local role authenticated;

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date + interval '2 months')::date, 12)$$,
  $$select m.month::date, s.currency, s.income_cents, s.spent_cents,
      s.saved_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '2 months',
      interval '1 month') as m(month)
    cross join lateral public.month_summary('50000000-0000-0000-0000-000000000001'::uuid, m.month::date) s
    order by m.month, s.currency$$,
  'the months of Home for Bob are the summary of each of them'
);

select results_eq(
  $$select month, provision_id, category_id, top_category_id, currency,
      share_cents
    from public.provision_shares_between('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '9 months')::date,
      (current_setting('test.m')::date + interval '30 months')::date)
    order by month, provision_id$$,
  $$select m.month::date, x.provision_id, x.category_id, x.top_category_id,
      x.currency, x.share_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '30 months',
      interval '1 month') as m(month)
    cross join lateral public.provision_shares('50000000-0000-0000-0000-000000000001'::uuid, m.month::date) x
    order by m.month, x.provision_id$$,
  'and the shares of the provisions are those of each month'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  'the budgets, 0 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  'the budgets, 1 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  'the budgets, 2 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  'the budgets, 3 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  'the budgets, 5 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress('50000000-0000-0000-0000-000000000001'::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  'the budgets, 7 months ago, are what one reading per month gave'
);

reset role;
select pg_temp.become('bob');
set local role authenticated;

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date + interval '2 months')::date, 12)$$,
  $$select m.month::date, s.currency, s.income_cents, s.spent_cents,
      s.saved_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '2 months',
      interval '1 month') as m(month)
    cross join lateral public.month_summary(current_setting('test.bob_space')::uuid, m.month::date) s
    order by m.month, s.currency$$,
  'Bobs months are the summary of each of them'
);

select results_eq(
  $$select month, provision_id, category_id, top_category_id, currency,
      share_cents
    from public.provision_shares_between(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '9 months')::date,
      (current_setting('test.m')::date + interval '30 months')::date)
    order by month, provision_id$$,
  $$select m.month::date, x.provision_id, x.category_id, x.top_category_id,
      x.currency, x.share_cents
    from generate_series(
      current_setting('test.m')::timestamp - interval '9 months',
      current_setting('test.m')::timestamp + interval '30 months',
      interval '1 month') as m(month)
    cross join lateral public.provision_shares(current_setting('test.bob_space')::uuid, m.month::date) x
    order by m.month, x.provision_id$$,
  'and the shares of the provisions are those of each month'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '0 months')::date + 14)$$,
  'the budgets, 0 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '1 months')::date + 14)$$,
  'the budgets, 1 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '2 months')::date + 14)$$,
  'the budgets, 2 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '3 months')::date + 14)$$,
  'the budgets, 3 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '5 months')::date + 14)$$,
  'the budgets, 5 months ago, are what one reading per month gave'
);

select results_eq(
  $$select * from public.budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  $$select * from pg_temp.old_budget_progress(current_setting('test.bob_space')::uuid,
      (current_setting('test.m')::date - interval '7 months')::date + 14)$$,
  'the budgets, 7 months ago, are what one reading per month gave'
);

reset role;
select pg_temp.become('alice');
set local role authenticated;

select results_eq(
  $$select month, currency, income_cents, spent_cents, saved_cents
    from public.month_summaries(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '2 months')::date, 2)$$,
  $$select m.month, v.currency, v.income_cents::bigint,
      (v.spent_cents + coalesce((
        select sum(x.share_cents)
        from public.provision_shares(
          current_setting('test.alice_space')::uuid, m.month) x
        where x.currency = v.currency), 0))::bigint,
      0::bigint
    from (values
      (3, 'EUR', 0, 0), (3, 'USD', 0, 0),
      (2, 'EUR', 700, 7700), (2, 'USD', 30000, 0)
    ) as v (months_ago, currency, income_cents, spent_cents)
    cross join lateral (
      select (current_setting('test.m')::date
        - make_interval(months => v.months_ago))::date as month
    ) m
    order by 1, 2$$,
  'a month without a line counts its provisions only, a month with two '
  'currencies counts each, and the card line that repeats one counts once'
);

select results_eq(
  $$select amount_cents, rollover, carried_cents, spent_cents
    from public.budget_progress(current_setting('test.alice_space')::uuid,
      current_setting('test.m')::date + 20)
    where budget_id = 'c0000000-0000-0000-0000-000000000002'$$,
  $$values (4000::bigint, true, 0::bigint, 800::bigint)$$,
  'a budget set again after it ended carries nothing over'
);

select is_empty(
  $$select 1
    from public.budget_progress(current_setting('test.alice_space')::uuid,
      (current_setting('test.m')::date - interval '1 month')::date)
    where budget_id = 'c0000000-0000-0000-0000-000000000002'$$,
  'and does not show in the month it ended'
);

select is(
  (select array_agg(b.carried_cents = 0 order by m.ago desc)
   from (values (3), (2)) as m (ago)
   cross join lateral public.budget_progress(
     current_setting('test.alice_space')::uuid,
     (current_setting('test.m')::date - make_interval(months => m.ago))::date
   ) b
   where b.budget_id = 'c0000000-0000-0000-0000-000000000001'),
  array[false, true],
  'the month after one that does not carry starts from nothing'
);

reset role;
select pg_temp.become('carol');
set local role authenticated;

select is_empty(
  $$select * from public.month_summaries(
    current_setting('test.alice_space')::uuid, current_date, 12)$$,
  'who is not in a space reads none of its months'
);

select throws_ok(
  $$select 1 from private.transaction_links$$,
  '42501', null,
  'nobody reaches the links by the name of the closed schema'
);

reset role;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
set local role authenticated;

select is_empty(
  $$select 1 from public.v_transaction_links$$,
  'a token that names nobody reads no link'
);

reset role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
set local role service_role;

select is(
  (select count(*)::int from public.v_transaction_links),
  (select count(*)::int from public.transactions),
  'the server reads the links of every transaction'
);

reset role;

select * from finish();
rollback;
