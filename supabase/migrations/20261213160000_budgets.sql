-- Milestone 4: budgets, savings goal, dated projects and the budget month.
--
-- * A budget month starts on the space's budget_month_start_day (clamped to
--   the last day of short months) and is keyed by the first day of the
--   calendar month it starts in: with day 25, "2026-12-01" runs from
--   2026-12-25 to 2027-01-24.
-- * Only current accounts count in the budget. Every split of their
--   transactions is one flow, decided by its category and nothing else:
--   income, savings (the savings category, or an internal transfer whose
--   other leg is on a savings or investment account), internal transfer
--   (ignored), or expense (every other category). Uncategorized splits are
--   expenses when negative and income when positive. Amounts are net:
--   a refund in a category lowers its spending.
-- * A budget (one per category, or the total of the month when category_id
--   is null) keeps a stable id, used by the alerts of milestone 8; its
--   amount lives in budget_versions, one row per month it changed in, so a
--   change only affects the current month and the following ones.
-- * With rollover, what is left of a month (or its overspending) is added
--   to the next month.
-- * A savings goal is either the monthly amount to put aside or a project:
--   a target by a date, followed by the balance of a linked savings account
--   or by an amount entered by hand; its monthly effort is what is missing
--   divided by the budget months left, the current one included.
--
-- Every calculation is a SQL function run with the caller's rights
-- (security invoker), so it only sees what RLS shows the caller. Writes go
-- through SECURITY DEFINER RPCs that check membership.

-- ---------------------------------------------------------------------------
-- Budget month
-- ---------------------------------------------------------------------------

-- The first day of the budget month keyed p_month (any day of that calendar
-- month works).
create function public.budget_month_start(p_month date, p_start_day integer)
returns date
language sql
immutable
parallel safe
set search_path = ''
as $$
  select date_trunc('month', p_month::timestamp)::date
    + least(
        p_start_day,
        extract(day from
          date_trunc('month', p_month::timestamp)
          + interval '1 month' - interval '1 day')::integer
      ) - 1;
$$;

-- The key (first day of the calendar month) of the budget month holding
-- p_on.
create function public.budget_month_of(p_on date, p_start_day integer)
returns date
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
    when p_on >= public.budget_month_start(p_on, p_start_day)
      then date_trunc('month', p_on::timestamp)::date
    else (date_trunc('month', p_on::timestamp) - interval '1 month')::date
  end;
$$;

-- The first and last days of a budget month of a space the caller belongs
-- to; no row otherwise.
create function public.budget_month_bounds(p_space_id uuid, p_month date)
returns table (starts_on date, ends_on date)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    public.budget_month_start(p_month, s.budget_month_start_day),
    public.budget_month_start(
      (date_trunc('month', p_month::timestamp) + interval '1 month')::date,
      s.budget_month_start_day
    ) - 1
  from public.spaces s
  where s.id = p_space_id;
$$;

-- The budget month of a space today (server date).
create function private.current_budget_month(p_space_id uuid)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select public.budget_month_of(current_date, s.budget_month_start_day)
  from public.spaces s
  where s.id = p_space_id;
$$;

-- The currency most current accounts of the space use, EUR without any.
create function private.space_currency(p_space_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select a.currency from public.accounts a
     where a.owner_space_id = p_space_id and a.kind = 'checking'
     group by a.currency
     order by count(*) desc, a.currency
     limit 1),
    'EUR'
  );
$$;

create function public.set_budget_month_start_day(
  p_space_id uuid,
  p_day integer
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  if p_day is null or p_day not between 1 and 31 then
    raise exception 'the budget month starts on a day from 1 to 31'
      using errcode = '22023';
  end if;
  update public.spaces set budget_month_start_day = p_day
  where id = p_space_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Flows
-- ---------------------------------------------------------------------------

create type public.budget_flow as enum (
  'expense',
  'income',
  'savings',
  'transfer'
);

-- Every split of a current-account transaction (card mirrors left out),
-- with the flow it counts in.
create view public.v_budget_flows
with (security_invoker = true)
as
select
  s.id as split_id,
  s.transaction_id,
  s.space_id,
  t.booked_at,
  t.currency,
  s.amount_cents,
  s.category_id,
  coalesce(c.parent_id, c.id) as top_category_id,
  (case
    when c.system_kind = 'income' then 'income'
    when c.system_kind = 'savings' then 'savings'
    when c.system_kind = 'transfer' then
      case when pa.kind in ('savings', 'investment')
        then 'savings' else 'transfer' end
    when c.system_kind = 'uncategorized' then
      case when s.amount_cents < 0 then 'expense' else 'income' end
    else 'expense'
  end)::public.budget_flow as flow
from public.transaction_splits s
join public.transactions t on t.id = s.transaction_id
join public.accounts a on a.id = t.account_id
join public.categories c on c.id = s.category_id
left join public.transactions p on p.id = t.transfer_pair_id
left join public.accounts pa on pa.id = p.account_id
where a.kind = 'checking'
  and t.mirror_of is null;

-- Income, expenses and savings of a budget month, by currency (every
-- currency of the space's current accounts, plus any seen that month).
create function public.month_summary(p_space_id uuid, p_month date)
returns table (
  currency text,
  income_cents bigint,
  spent_cents bigint,
  saved_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with bounds as (
    select * from public.budget_month_bounds(p_space_id, p_month)
  ),
  month_flows as (
    select f.*
    from public.v_budget_flows f
    cross join bounds b
    where f.space_id = p_space_id
      and f.booked_at between b.starts_on and b.ends_on
  ),
  currencies as (
    select a.currency from public.accounts a
    where a.owner_space_id = p_space_id and a.kind = 'checking'
    union
    select f.currency from month_flows f
  )
  select
    c.currency,
    coalesce(sum(f.amount_cents) filter (where f.flow = 'income'), 0)::bigint,
    coalesce(-sum(f.amount_cents) filter (where f.flow = 'expense'), 0)::bigint,
    coalesce(-sum(f.amount_cents) filter (where f.flow = 'savings'), 0)::bigint
  from currencies c
  cross join bounds
  left join month_flows f on f.currency = c.currency
  group by c.currency
  order by c.currency;
$$;

-- ---------------------------------------------------------------------------
-- Budgets
-- ---------------------------------------------------------------------------

create table public.budgets (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  -- null: the total spending of the month.
  category_id uuid references public.categories (id) on delete cascade,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint budgets_one_per_category unique nulls not distinct
    (space_id, category_id)
);

create index budgets_category_id_idx on public.budgets (category_id);

-- The amount of a budget from valid_from (a budget month key) until the
-- next version; a null amount ends the budget.
create table public.budget_versions (
  budget_id uuid not null references public.budgets (id) on delete cascade,
  valid_from date not null check (extract(day from valid_from) = 1),
  amount_cents bigint check (amount_cents is null or amount_cents > 0),
  rollover boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (budget_id, valid_from)
);

-- A budget's category belongs to its space and is not a system category.
create function private.check_budget_category()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.category_id is not null and not exists (
    select 1 from public.categories c
    where c.id = new.category_id
      and c.space_id = new.space_id
      and c.system_kind is null
  ) then
    raise exception 'a budget needs a non-system category of its space'
      using errcode = '22023';
  end if;
  return new;
end;
$$;

create trigger budgets_check_category
before insert or update of category_id, space_id on public.budgets
for each row execute function private.check_budget_category();

-- Spending and limit of every budget active in a budget month.
-- carried_cents is what rollover brought from the previous month;
-- available_cents = amount_cents + carried_cents.
create function public.budget_progress(p_space_id uuid, p_month date)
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
          and f.currency = budget.currency
          and f.booked_at
            between public.budget_month_start(cursor_month, start_day)
            and public.budget_month_start(
              (cursor_month + interval '1 month')::date, start_day) - 1
          and (
            budget.category_id is null
            or budget.category_id in (f.category_id, f.top_category_id)
          );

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

-- Sets the amount of the budget of a category (null: the total of the
-- month) from the current budget month on. Returns the budget id.
create function public.set_budget(
  p_space_id uuid,
  p_category_id uuid,
  p_amount_cents bigint,
  p_rollover boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_month date;
  result uuid;
  previous_found boolean;
  previous_amount bigint;
  previous_rollover boolean;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'a budget needs a positive amount' using errcode = '22023';
  end if;
  if p_category_id is not null then
    perform private.check_space_category(p_space_id, p_category_id);
  end if;
  current_month := private.current_budget_month(p_space_id);

  select b.id into result from public.budgets b
  where b.space_id = p_space_id
    and b.category_id is not distinct from p_category_id;
  if not found then
    insert into public.budgets (space_id, category_id, currency, created_by)
    values (
      p_space_id, p_category_id, private.space_currency(p_space_id),
      (select auth.uid())
    )
    returning id into result;
  end if;

  delete from public.budget_versions v
  where v.budget_id = result and v.valid_from >= current_month;

  select true, v.amount_cents, v.rollover
  into previous_found, previous_amount, previous_rollover
  from public.budget_versions v
  where v.budget_id = result
  order by v.valid_from desc
  limit 1;

  if previous_found is null
    or previous_amount is distinct from p_amount_cents
    or previous_rollover is distinct from coalesce(p_rollover, false)
  then
    insert into public.budget_versions
      (budget_id, valid_from, amount_cents, rollover)
    values (result, current_month, p_amount_cents, coalesce(p_rollover, false));
  end if;

  return result;
end;
$$;

-- Ends a budget from the current budget month on; the past months keep it.
create function public.delete_budget(p_budget_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  budget public.budgets;
  current_month date;
  last_amount bigint;
  remaining integer;
begin
  select * into budget from public.budgets where id = p_budget_id;
  if not found or not public.is_space_member(budget.space_id) then
    raise exception 'budget not found' using errcode = '42501';
  end if;
  current_month := private.current_budget_month(budget.space_id);

  delete from public.budget_versions v
  where v.budget_id = budget.id and v.valid_from >= current_month;

  select count(*) into remaining
  from public.budget_versions v where v.budget_id = budget.id;

  if remaining = 0 then
    delete from public.budgets where id = budget.id;
    return;
  end if;

  select v.amount_cents into last_amount
  from public.budget_versions v
  where v.budget_id = budget.id
  order by v.valid_from desc
  limit 1;

  if last_amount is not null then
    insert into public.budget_versions (budget_id, valid_from, amount_cents)
    values (budget.id, current_month, null);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Savings goal and projects
-- ---------------------------------------------------------------------------

create type public.savings_goal_kind as enum ('monthly', 'project');

create table public.savings_goals (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  kind public.savings_goal_kind not null,
  -- Projects only.
  name text check (name is null or length(btrim(name)) between 1 and 50),
  target_cents bigint not null check (target_cents > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  -- Projects only: the date the target is needed by.
  due_on date,
  -- Projects only: a savings or investment account whose balance is the
  -- amount put aside.
  account_id uuid references public.accounts (id) on delete set null,
  -- Projects without an account: the amount put aside, entered by hand.
  saved_cents bigint not null default 0 check (saved_cents >= 0),
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint savings_goals_shape check (
    (kind = 'monthly' and name is null and due_on is null
      and account_id is null and saved_cents = 0)
    or (kind = 'project' and name is not null and due_on is not null)
  )
);

create index savings_goals_space_id_idx on public.savings_goals (space_id);
create index savings_goals_account_id_idx on public.savings_goals (account_id);

-- One monthly savings goal per space.
create unique index savings_goals_one_monthly
  on public.savings_goals (space_id) where kind = 'monthly';

create trigger savings_goals_set_updated_at
before update on public.savings_goals
for each row execute function public.set_updated_at();

-- Progress of every goal of a space in a budget month: the monthly goal
-- counts the month's savings in its currency; a project counts its
-- account's balance, or the amount entered by hand.
create function public.savings_goal_progress(p_space_id uuid, p_month date)
returns table (
  goal_id uuid,
  kind public.savings_goal_kind,
  name text,
  currency text,
  target_cents bigint,
  due_on date,
  account_id uuid,
  saved_cents bigint,
  months_left integer,
  monthly_effort_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day
    from public.spaces s where s.id = p_space_id
  ),
  summary as (
    select * from public.month_summary(p_space_id, p_month)
  ),
  goals as (
    select
      g.*,
      case
        when g.kind = 'monthly' then coalesce(
          (select x.saved_cents from summary x where x.currency = g.currency),
          0
        )
        when g.account_id is not null then coalesce(a.balance_cents, 0)
        else g.saved_cents
      end as progress_cents,
      case when g.kind = 'project' then greatest(
        (
          (extract(year from public.budget_month_of(g.due_on, sp.start_day))
            - extract(year from p_month)) * 12
          + extract(month from public.budget_month_of(g.due_on, sp.start_day))
          - extract(month from p_month)
        )::integer + 1,
        0
      ) end as left_months
    from public.savings_goals g
    cross join space sp
    left join public.accounts a on a.id = g.account_id
    where g.space_id = p_space_id
  )
  select
    g.id,
    g.kind,
    g.name,
    g.currency,
    g.target_cents,
    g.due_on,
    g.account_id,
    g.progress_cents,
    g.left_months,
    case when g.kind = 'project' then ceil(
      greatest(g.target_cents - g.progress_cents, 0)::numeric
      / greatest(g.left_months, 1)
    )::bigint end
  from goals g
  order by g.kind, g.due_on, g.created_at, g.id;
$$;

-- Sets the monthly savings goal of a space. Returns its id.
create function public.set_monthly_savings_goal(
  p_space_id uuid,
  p_target_cents bigint
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  result uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  if p_target_cents is null or p_target_cents <= 0 then
    raise exception 'a goal needs a positive amount' using errcode = '22023';
  end if;

  update public.savings_goals g
  set target_cents = p_target_cents
  where g.space_id = p_space_id and g.kind = 'monthly'
  returning g.id into result;

  if result is null then
    insert into public.savings_goals
      (space_id, kind, target_cents, currency, created_by)
    values (
      p_space_id, 'monthly', p_target_cents,
      private.space_currency(p_space_id), (select auth.uid())
    )
    returning id into result;
  end if;
  return result;
end;
$$;

-- Checks a project's fields; returns its currency (the linked account's,
-- else the space's).
create function private.project_currency(
  p_space_id uuid,
  p_name text,
  p_target_cents bigint,
  p_due_on date,
  p_account_id uuid,
  p_saved_cents bigint
)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result text;
begin
  if p_name is null or length(btrim(p_name)) not between 1 and 50 then
    raise exception 'a project needs a name' using errcode = '22023';
  end if;
  if p_target_cents is null or p_target_cents <= 0 then
    raise exception 'a goal needs a positive amount' using errcode = '22023';
  end if;
  if p_due_on is null then
    raise exception 'a project needs a date' using errcode = '22023';
  end if;
  if p_saved_cents is null or p_saved_cents < 0 then
    raise exception 'the amount put aside cannot be negative'
      using errcode = '22023';
  end if;
  if p_account_id is null then
    return private.space_currency(p_space_id);
  end if;
  select a.currency into result from public.accounts a
  where a.id = p_account_id
    and a.owner_space_id = p_space_id
    and a.kind in ('savings', 'investment');
  if not found then
    raise exception 'a project follows a savings account of its space'
      using errcode = '22023';
  end if;
  return result;
end;
$$;

create function public.create_project(
  p_space_id uuid,
  p_name text,
  p_target_cents bigint,
  p_due_on date,
  p_account_id uuid default null,
  p_saved_cents bigint default 0
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_currency text;
  result uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  project_currency := private.project_currency(
    p_space_id, p_name, p_target_cents, p_due_on, p_account_id, p_saved_cents
  );
  insert into public.savings_goals (
    space_id, kind, name, target_cents, currency, due_on, account_id,
    saved_cents, created_by
  )
  values (
    p_space_id, 'project', btrim(p_name), p_target_cents, project_currency,
    p_due_on, p_account_id, p_saved_cents, (select auth.uid())
  )
  returning id into result;
  return result;
end;
$$;

create function public.update_project(
  p_project_id uuid,
  p_name text,
  p_target_cents bigint,
  p_due_on date,
  p_account_id uuid default null,
  p_saved_cents bigint default 0
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project public.savings_goals;
  project_currency text;
begin
  select * into project from public.savings_goals
  where id = p_project_id and kind = 'project';
  if not found or not public.is_space_member(project.space_id) then
    raise exception 'project not found' using errcode = '42501';
  end if;
  project_currency := private.project_currency(
    project.space_id, p_name, p_target_cents, p_due_on, p_account_id,
    p_saved_cents
  );
  update public.savings_goals
  set name = btrim(p_name),
      target_cents = p_target_cents,
      currency = project_currency,
      due_on = p_due_on,
      account_id = p_account_id,
      saved_cents = p_saved_cents
  where id = p_project_id;
end;
$$;

create function public.delete_savings_goal(p_goal_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.savings_goals g
  where g.id = p_goal_id and public.is_space_member(g.space_id);
  if not found then
    raise exception 'goal not found' using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke all on public.budgets, public.budget_versions, public.savings_goals,
  public.v_budget_flows
from anon, authenticated;

grant select on public.budgets, public.budget_versions, public.savings_goals,
  public.v_budget_flows
to authenticated;

grant select on public.budgets, public.budget_versions, public.savings_goals
to service_role;

revoke execute on function
  private.current_budget_month(uuid),
  private.space_currency(uuid),
  private.check_budget_category(),
  private.project_currency(uuid, text, bigint, date, uuid, bigint)
from public, anon, authenticated;

revoke execute on function
  public.budget_month_start(date, integer),
  public.budget_month_of(date, integer),
  public.budget_month_bounds(uuid, date),
  public.set_budget_month_start_day(uuid, integer),
  public.month_summary(uuid, date),
  public.budget_progress(uuid, date),
  public.set_budget(uuid, uuid, bigint, boolean),
  public.delete_budget(uuid),
  public.savings_goal_progress(uuid, date),
  public.set_monthly_savings_goal(uuid, bigint),
  public.create_project(uuid, text, bigint, date, uuid, bigint),
  public.update_project(uuid, text, bigint, date, uuid, bigint),
  public.delete_savings_goal(uuid)
from public, anon;

grant execute on function
  public.budget_month_start(date, integer),
  public.budget_month_of(date, integer)
to authenticated, service_role;

grant execute on function
  public.budget_month_bounds(uuid, date),
  public.set_budget_month_start_day(uuid, integer),
  public.month_summary(uuid, date),
  public.budget_progress(uuid, date),
  public.set_budget(uuid, uuid, bigint, boolean),
  public.delete_budget(uuid),
  public.savings_goal_progress(uuid, date),
  public.set_monthly_savings_goal(uuid, bigint),
  public.create_project(uuid, text, bigint, date, uuid, bigint),
  public.update_project(uuid, text, bigint, date, uuid, bigint),
  public.delete_savings_goal(uuid)
to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.budgets enable row level security;
alter table public.budget_versions enable row level security;
alter table public.savings_goals enable row level security;

create policy budgets_select_member on public.budgets
for select to authenticated
using (public.is_space_member(space_id));

create policy budget_versions_select_member on public.budget_versions
for select to authenticated
using (
  exists (
    select 1 from public.budgets b
    where b.id = budget_id and public.is_space_member(b.space_id)
  )
);

create policy savings_goals_select_member on public.savings_goals
for select to authenticated
using (public.is_space_member(space_id));
