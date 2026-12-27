-- V1.1, contributions to the joint account: who pays what each month.
--
-- * The members of a shared space agree on a plan: the monthly need of the
--   joint account, the day the money is expected, and the share of each. The
--   shares are equal, in proportion to the incomes, or free. A plan is a
--   shared setting: it goes through the requests of the space.
-- * Plans are versioned by budget month, like budgets: a new one changes
--   nothing to the months behind.
-- * The need is computed from what the space already plans (budgets,
--   provisions, regular expenses, savings), and may be typed instead.
-- * The transfers that reach the joint account are recognized: from who sent
--   the same one before, from the name in the label, from the account it left,
--   or from its amount. A member can always say who a transfer comes from.
-- * A transfer ticks the contribution of its month; one more is exceptional.
-- * The member whose transfer has not come is reminded once a month.
--
-- An income stays with its owner: the others see it only if they accept it,
-- and shares in proportion to the incomes, which tell them, need that too.

create type public.contribution_mode as enum
  ('equal', 'income_ratio', 'custom');

-- Who a transfer comes from: recognized, told by a member, or told not to be
-- a contribution.
create type public.contribution_source as enum ('auto', 'manual', 'rejected');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- What a shared space agreed on, in force from the budget month valid_from
-- until the next version. Without a mode, nothing is asked any more.
create table public.contribution_plans (
  space_id uuid not null references public.spaces (id) on delete cascade,
  -- The key of a budget month.
  valid_from date not null check (extract(day from valid_from) = 1),
  mode public.contribution_mode,
  need_cents bigint check (need_cents > 0),
  -- What the need was computed to be when the plan was proposed.
  computed_cents bigint check (computed_cents >= 0),
  currency text check (currency ~ '^[A-Z]{3}$'),
  -- The day of the calendar month the transfers are expected.
  due_day integer check (due_day between 1 and 31),
  -- {user_id: cents}. A member who left takes their share away.
  shares jsonb check (jsonb_typeof(shares) = 'object'),
  primary key (space_id, valid_from),
  constraint contribution_plans_shape check (
    num_nulls(mode, need_cents, computed_cents, currency, due_day, shares)
      in (0, 6)
  )
);

-- The transfers to the joint accounts of a space whose sender is known.
create table public.contributions (
  transaction_id uuid primary key references public.transactions (id)
    on delete cascade,
  space_id uuid not null references public.spaces (id) on delete cascade,
  -- Null when rejected, and for someone who deleted their account.
  user_id uuid references auth.users (id) on delete set null,
  source public.contribution_source not null,
  created_at timestamptz not null default clock_timestamp()
);

create index contributions_space_id_idx on public.contributions (space_id);
create index contributions_user_id_idx on public.contributions (user_id);

-- ---------------------------------------------------------------------------
-- Months and shares
-- ---------------------------------------------------------------------------

-- The day the transfers of a budget month are expected: p_due_day falls once
-- in each, in one calendar month or the next.
create function private.contribution_due_on(
  p_month date,
  p_start_day integer,
  p_due_day integer
)
returns date
language sql
immutable
set search_path = ''
as $$
  select least(
    public.budget_month_start(
      case when p_due_day >= p_start_day then p_month
        else (p_month + interval '1 month')::date end,
      p_due_day
    ),
    public.budget_month_start(
      (p_month + interval '1 month')::date, p_start_day) - 1
  );
$$;

-- The plan in force in a budget month; no row without any.
create function private.contribution_plan_at(p_space_id uuid, p_month date)
returns setof public.contribution_plans
language sql
stable
security definer
set search_path = ''
as $$
  select p.*
  from (
    select x.* from public.contribution_plans x
    where x.space_id = p_space_id and x.valid_from <= p_month
    order by x.valid_from desc
    limit 1
  ) p
  where p.mode is not null;
$$;

-- Whether p_received pays a share: a transfer rounded down to the euro does.
create function private.contribution_covers(
  p_received bigint,
  p_share bigint
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_received > 0 and p_received + 100 > p_share;
$$;

-- The need divided between the current members, {user_id: cents}: in equal
-- parts, or in proportion to the incomes. In whole euros when the need is
-- one; what the division leaves goes to the largest remainders, ties by user
-- id. The app shows the same result before it is asked for.
create function private.contribution_shares(
  p_space_id uuid,
  p_mode public.contribution_mode,
  p_need_cents bigint
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with unit as (
    select case when p_need_cents % 100 = 0 then 100 else 1 end as cents
  ),
  weights as (
    select m.user_id,
      (case when p_mode = 'income_ratio' then p.monthly_income_cents
        else 1 end)::numeric as weight
    from public.space_members m
    join public.profiles p on p.id = m.user_id
    where m.space_id = p_space_id
  ),
  exact as (
    select w.user_id, u.cents, p_need_cents / u.cents as units,
      div(p_need_cents / u.cents * w.weight, sum(w.weight) over ())
        as base,
      mod(p_need_cents / u.cents * w.weight, sum(w.weight) over ())
        as remainder
    from weights w
    cross join unit u
  ),
  ranked as (
    select e.*,
      row_number() over (order by e.remainder desc, e.user_id) as rank,
      e.units - sum(e.base) over () as left_over
    from exact e
  )
  select jsonb_object_agg(r.user_id,
    ((r.base + case when r.rank <= r.left_over then 1 else 0 end)
      * r.cents)::bigint)
  from ranked r;
$$;

-- What a shared space plans to pay each month, in its currency:
-- * budget: the budget of the whole month, or else the budget of each
--   category; the one of a subcategory only when its category has none;
-- * provision: what the provisions no budget covers set aside this month;
-- * recurring: the regular expenses no budget covers (item_id is their latest
--   transaction): rent, water and internet rarely have a budget;
-- * savings: the monthly goal, or else what each project needs.
create function public.contribution_need(p_space_id uuid, p_month date)
returns table (kind text, item_id uuid, currency text, amount_cents bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with space as (
    select s.id, date_trunc('month', p_month::timestamp)::date as month,
      private.space_currency(s.id) as currency
    from public.spaces s
    where s.id = p_space_id
      and s.kind = 'shared'
      and public.is_space_member(s.id)
  ),
  budgets as (
    select b.id, b.category_id, c.parent_id, v.amount_cents
    from space sp
    join public.budgets b on b.space_id = sp.id and b.currency = sp.currency
    left join public.categories c on c.id = b.category_id
    cross join lateral (
      select x.amount_cents from public.budget_versions x
      where x.budget_id = b.id and x.valid_from <= sp.month
      order by x.valid_from desc
      limit 1
    ) v
    where v.amount_cents is not null
  ),
  counted as (
    select b.* from budgets b
    where case
      when exists (select 1 from budgets x where x.category_id is null)
        then b.category_id is null
      else not exists (
        select 1 from budgets x where x.category_id = b.parent_id
      )
    end
  ),
  goals as (
    select g.goal_id, g.kind,
      case when g.kind = 'monthly' then g.target_cents
        when g.months_left > 0 then g.monthly_effort_cents end as cents
    from space sp
    cross join lateral public.savings_goal_progress(sp.id, sp.month) g
    where g.currency = sp.currency
  ),
  items as (
    select 1 as rank, 'budget' as kind, b.id, b.amount_cents
    from counted b
    union all
    select 2, 'provision', x.provision_id, x.share_cents
    from space sp
    cross join lateral public.provision_shares(sp.id, sp.month) x
    where x.currency = sp.currency
      and not exists (
        select 1 from counted b
        where b.category_id is null
          or b.category_id in (x.category_id, x.top_category_id)
      )
    union all
    select 3, 'recurring', f.transaction_id, -r.amount_cents
    from space sp
    cross join lateral public.recurring_series(sp.id) r
    cross join lateral (
      select x.transaction_id, x.category_id, x.top_category_id, x.flow
      from public.transactions t
      join public.v_budget_flows x
        on x.transaction_id = t.id and x.space_id = sp.id
      where t.account_id = r.account_id
        and t.signature = r.signature
        and t.booked_at = r.last_booked_on
        and t.amount_cents = r.amount_cents
      order by abs(x.amount_cents) desc, x.transaction_id
      limit 1
    ) f
    where r.currency = sp.currency
      and r.amount_cents < 0
      and f.flow = 'expense'
      and not exists (
        select 1 from counted b
        where b.category_id is null
          or b.category_id in (f.category_id, f.top_category_id)
      )
    union all
    select 4, 'savings', g.goal_id, g.cents
    from goals g
    where g.kind = 'monthly'
      or not exists (select 1 from goals x where x.kind = 'monthly')
  )
  select i.kind, i.id, sp.currency, i.amount_cents
  from items i
  cross join space sp
  where i.amount_cents > 0
  order by i.rank, i.amount_cents desc, i.id;
$$;

-- ---------------------------------------------------------------------------
-- What arrived
-- ---------------------------------------------------------------------------

-- The month each contribution of a space counts in, in the order they came:
-- the first of these whose share is not paid yet by its sender:
-- 1. the month before, up to ten days after it was expected: what is due on
--    the 30th often arrives on the 2nd;
-- 2. the month it was booked in;
-- 3. the next one, from ten days before it is expected;
-- 4. the month before, however late.
-- A transfer that none of them waits for is exceptional in its own month, if
-- a plan was in force.
create function private.contribution_ledger(p_space_id uuid)
returns table (
  transaction_id uuid,
  user_id uuid,
  amount_cents bigint,
  booked_at date,
  month date,
  exceptional boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  start_day integer;
  own_month date;
  chosen date;
  transfer record;
  -- What each sender paid of each month: {"user_id/month": cents}.
  paid jsonb := '{}';
begin
  select s.budget_month_start_day into start_day
  from public.spaces s where s.id = p_space_id;

  for transfer in
    select c.transaction_id, c.user_id, t.amount_cents, t.booked_at
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id
    join public.accounts a on a.id = t.account_id
    where c.space_id = p_space_id
      and c.source <> 'rejected'
      and a.owner_space_id = p_space_id
    order by t.booked_at, t.id
  loop
    own_month := public.budget_month_of(transfer.booked_at, start_day);

    select x.month into chosen
    from (
      values
        (1, (own_month - interval '1 month')::date),
        (2, own_month),
        (3, (own_month + interval '1 month')::date),
        (4, (own_month - interval '1 month')::date)
    ) as x (rank, month)
    cross join lateral private.contribution_plan_at(p_space_id, x.month) p
    cross join lateral (
      select (p.shares ->> transfer.user_id::text)::bigint as share,
        coalesce((paid ->> concat(transfer.user_id, '/', x.month))::bigint, 0)
          as paid,
        private.contribution_due_on(x.month, start_day, p.due_day) as due_on
    ) y
    where y.share > 0
      and not private.contribution_covers(y.paid, y.share)
      and case x.rank
        when 1 then transfer.booked_at <= y.due_on + 10
        when 3 then transfer.booked_at >= y.due_on - 10
        else true
      end
    order by x.rank
    limit 1;

    if chosen is not null then
      paid := paid || jsonb_build_object(
        concat(transfer.user_id, '/', chosen),
        coalesce((paid ->> concat(transfer.user_id, '/', chosen))::bigint, 0)
          + transfer.amount_cents
      );
    end if;

    transaction_id := transfer.transaction_id;
    user_id := transfer.user_id;
    amount_cents := transfer.amount_cents;
    booked_at := transfer.booked_at;
    month := coalesce(chosen, own_month);
    exceptional := chosen is null and exists (
      select 1 from private.contribution_plan_at(p_space_id, own_month)
    );
    return next;
  end loop;
end;
$$;

-- p_days working days after p_on; bank holidays are not known.
create function private.working_days_after(p_on date, p_days integer)
returns date
language sql
immutable
set search_path = ''
as $$
  select max(x.on_day)
  from (
    select p_on + n as on_day
    from generate_series(1, p_days * 2 + 5) n
    where extract(isodow from p_on + n) < 6
    order by n
    limit p_days
  ) x;
$$;

-- What each member was asked and paid, over the last twelve budget months,
-- this one and the next: a row when either is the case.
-- * received_cents: what counts for their share;
-- * extra_cents: their exceptional contributions;
-- * arrived_on: the day their share was paid, null while it is not;
-- * is_late: not paid two working days after it was expected, when the
--   current accounts are known since: read at the bank or, for those kept by
--   hand, up to their last transaction.
create function private.contribution_months_at(
  p_space_id uuid,
  p_today date
)
returns table (
  month date,
  user_id uuid,
  currency text,
  expected_cents bigint,
  received_cents bigint,
  extra_cents bigint,
  due_on date,
  arrived_on date,
  is_late boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day,
      public.budget_month_of(p_today, s.budget_month_start_day)
        as current_month,
      private.space_currency(s.id) as currency,
      (
        select max(
          case
            when a.connection_id is not null then a.balance_at::date
            else (
              select max(t.booked_at) from public.transactions t
              where t.account_id = a.id
            )
          end
        )
        from public.accounts a
        where a.owner_space_id = s.id and a.kind = 'checking'
      ) as known_on
    from public.spaces s
    where s.id = p_space_id
  ),
  asked as (
    select x.month, s.key::uuid as user_id, s.value::bigint as cents,
      private.contribution_due_on(x.month, sp.start_day, p.due_day) as due_on
    from space sp
    cross join lateral (
      select (sp.current_month + make_interval(months => n))::date as month
      from generate_series(-12, 1) n
    ) x
    cross join lateral private.contribution_plan_at(p_space_id, x.month) p
    cross join lateral jsonb_each_text(p.shares) s
    where s.value::bigint > 0
  ),
  transfers as (
    select l.*,
      sum(l.amount_cents) over (
        partition by l.user_id, l.month, l.exceptional
        order by l.booked_at, l.transaction_id
      ) as so_far
    from private.contribution_ledger(p_space_id) l
    cross join space sp
    where l.month >= sp.current_month - interval '12 months'
  ),
  people as (
    select a.month, a.user_id from asked a
    union
    select t.month, t.user_id from transfers t
  ),
  totals as (
    select p.month, p.user_id, a.cents as expected, a.due_on,
      coalesce(sum(t.amount_cents) filter (where not t.exceptional), 0)::bigint
        as received,
      coalesce(sum(t.amount_cents) filter (where t.exceptional), 0)::bigint
        as extra,
      min(t.booked_at) filter (
        where not t.exceptional
          and private.contribution_covers(t.so_far::bigint, a.cents)
      ) as arrived_on
    from people p
    left join asked a on a.month = p.month and a.user_id = p.user_id
    left join transfers t
      on t.month = p.month and t.user_id is not distinct from p.user_id
    group by p.month, p.user_id, a.cents, a.due_on
  )
  select t.month, t.user_id, sp.currency, t.expected, t.received, t.extra,
    t.due_on, t.arrived_on,
    coalesce(
      t.arrived_on is null
      and p_today > l.last_day
      and sp.known_on >= l.last_day,
      false
    )
  from totals t
  cross join space sp
  cross join lateral (
    select private.working_days_after(t.due_on, 2) as last_day
  ) l
  order by t.month desc, t.user_id;
$$;

-- The same today, for the members of the space.
create function public.contribution_months(p_space_id uuid)
returns table (
  month date,
  user_id uuid,
  currency text,
  expected_cents bigint,
  received_cents bigint,
  extra_cents bigint,
  due_on date,
  arrived_on date,
  is_late boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select x.*
  from private.contribution_months_at(p_space_id, current_date) x
  where public.is_space_member(p_space_id);
$$;

-- ---------------------------------------------------------------------------
-- Recognizing who a transfer comes from
-- ---------------------------------------------------------------------------

-- The transfers that reached the joint accounts of a space over the last
-- thirteen months and that nobody was found for.
create function private.unknown_transfers(p_space_id uuid)
returns table (
  transaction_id uuid,
  signature text,
  label text,
  amount_cents bigint,
  booked_at date
)
language sql
stable
security definer
set search_path = ''
as $$
  select t.id, t.signature,
    concat(' ', t.normalized_label, ' ',
      public.normalize_label(t.counterparty), ' '),
    t.amount_cents, t.booked_at
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = p_space_id
    and a.kind = 'checking'
    and not a.is_card
    and t.currency = private.space_currency(p_space_id)
    and t.status = 'booked'
    and t.amount_cents > 0
    and t.mirror_of is null
    and t.transfer_pair_id is null
    and t.booked_at >= current_date - interval '13 months'
    and not exists (
      select 1 from public.contributions c where c.transaction_id = t.id
    );
$$;

-- The members who may have sent each unknown transfer: it came within ten days
-- of the day their share was expected, for what is missing of it, to the euro.
create function private.contribution_guesses(p_space_id uuid)
returns table (transaction_id uuid, user_id uuid, booked_at date)
language sql
stable
security definer
set search_path = ''
as $$
  select distinct u.transaction_id, m.user_id, u.booked_at
  from private.contribution_months_at(p_space_id, current_date) x
  join public.space_members m
    on m.space_id = p_space_id and m.user_id = x.user_id
  join private.unknown_transfers(p_space_id) u
    on abs(u.booked_at - x.due_on) <= 10
    and abs(x.expected_cents - x.received_cents - u.amount_cents) < 100
  where x.arrived_on is null;
$$;

-- Finds who the transfers to the joint accounts of a shared space come from.
-- Each step only looks at what the steps before it left:
-- 1. what a member said of the last transfer with the same signature;
-- 2. the whole name of one member in the label;
-- 3. a transfer of the same amount that left a personal account of one
--    member, within three days, and that explains no other contribution;
-- 4. the only member who still owes that amount around that day.
create function private.match_contributions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_shared(p_space_id) then
    return;
  end if;

  -- What turned out not to be a transfer to the space.
  delete from public.contributions c
  using public.transactions t
  join public.accounts a on a.id = t.account_id
  where c.space_id = p_space_id
    and t.id = c.transaction_id
    and (
      a.owner_space_id <> p_space_id
      or t.mirror_of is not null
      or t.transfer_pair_id is not null
    );

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, told.user_id,
    case when told.user_id is null then 'rejected' else 'auto' end
      ::public.contribution_source
  from private.unknown_transfers(p_space_id) u
  cross join lateral (
    select c.user_id, c.source
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id
    where c.space_id = p_space_id
      and c.source <> 'auto'
      and t.signature = u.signature
    order by c.created_at desc, c.transaction_id
    limit 1
  ) told
  where told.source = 'rejected'
    or exists (
      select 1 from public.space_members m
      where m.space_id = p_space_id and m.user_id = told.user_id
    );

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, (array_agg(m.user_id))[1], 'auto'
  from private.unknown_transfers(p_space_id) u
  join public.space_members m on m.space_id = p_space_id
  join public.profiles p on p.id = m.user_id
  cross join lateral (
    select public.normalize_label(p.display_name) as name
  ) n
  where length(n.name) >= 3
    and not exists (
      select 1 from regexp_split_to_table(n.name, ' ') as word
      where strpos(u.label, concat(' ', word, ' ')) = 0
    )
  group by u.transaction_id
  having count(*) = 1;

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, (array_agg(x.user_id))[1], 'auto'
  from private.unknown_transfers(p_space_id) u
  cross join lateral (
    select m.user_id
    from public.space_members m
    where m.space_id = p_space_id
      and (
        select count(*)
        from public.transactions t
        join public.accounts a on a.id = t.account_id
        join public.spaces s on s.id = a.owner_space_id
        where s.personal_owner_id = m.user_id
          and t.amount_cents = -u.amount_cents
          and t.currency = private.space_currency(p_space_id)
          and t.status = 'booked'
          and t.mirror_of is null
          and t.transfer_pair_id is null
          and abs(t.booked_at - u.booked_at) <= 3
          and not exists (
            select 1 from public.settlements x where x.transaction_id = t.id
          )
      ) > (
        select count(*)
        from public.contributions c
        join public.transactions t on t.id = c.transaction_id
        where c.user_id = m.user_id
          and t.amount_cents = u.amount_cents
          and abs(t.booked_at - u.booked_at) <= 3
      )
  ) x
  group by u.transaction_id
  having count(*) = 1;

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select distinct on (g.user_id) g.transaction_id, p_space_id, g.user_id,
    'auto'
  from (
    select x.*, count(*) over (partition by x.transaction_id) as people
    from private.contribution_guesses(p_space_id) x
  ) g
  where g.people = 1
  order by g.user_id, g.booked_at, g.transaction_id;

  -- A reminder that stays must not cost the transactions.
  begin
    perform private.forget_contribution_reminders(p_space_id);
  exception when others then
    raise warning 'contribution reminders not removed: %', sqlstate;
  end;
end;
$$;

-- What is known of the transfers to the joint accounts:
-- * known: who sent it, and the month it counts in;
-- * rejected: a member said that it is not a contribution;
-- * unknown: several members may have sent it, one of them has to say.
create function public.contribution_transfers(p_space_id uuid)
returns table (
  transaction_id uuid,
  status text,
  user_id uuid,
  month date,
  exceptional boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.transaction_id, 'known', l.user_id, l.month, l.exceptional
  from private.contribution_ledger(p_space_id) l
  where public.is_space_member(p_space_id)
  union all
  select c.transaction_id, 'rejected', null, null, false
  from public.contributions c
  where c.space_id = p_space_id
    and c.source = 'rejected'
    and public.is_space_member(p_space_id)
  union all
  select distinct g.transaction_id, 'unknown', null::uuid, null::date, false
  from private.contribution_guesses(p_space_id) g
  where public.is_space_member(p_space_id);
$$;

-- Same contract; also recognizes the contributions to the shared spaces the
-- account takes part in.
create or replace function private.refresh_account_transactions(
  p_account_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target uuid;
begin
  perform private.refresh_account_categories(p_account_id);
  perform private.match_provisions(a.owner_space_id)
  from public.accounts a where a.id = p_account_id;
  for target in
    select m.space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id
    join public.space_members m on m.user_id = s.personal_owner_id
    join public.spaces shared on shared.id = m.space_id
      and shared.kind = 'shared'
    where a.id = p_account_id
    union
    select a.owner_space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id and s.kind = 'shared'
    where a.id = p_account_id
  loop
    perform private.match_settlements(target);
    perform private.match_contributions(target);
  end loop;
end;
$$;

-- Says who a transfer to a joint account comes from, or that it is not a
-- contribution when p_user_id is null. The transfers with the same signature
-- follow, unless a member already said something else of them.
create function public.set_contribution(
  p_transaction_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target record;
begin
  select a.owner_space_id as space_id, t.signature into target
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  join public.spaces s on s.id = a.owner_space_id and s.kind = 'shared'
  where t.id = p_transaction_id
    and a.kind = 'checking'
    and t.status = 'booked'
    and t.amount_cents > 0
    and t.mirror_of is null
    and t.transfer_pair_id is null;
  if not found or not public.is_space_member(target.space_id) then
    raise exception 'transfer not found' using errcode = '42501';
  end if;
  if p_user_id is not null and not exists (
    select 1 from public.space_members m
    where m.space_id = target.space_id and m.user_id = p_user_id
  ) then
    raise exception 'a contribution comes from a member'
      using errcode = '22023';
  end if;

  insert into public.contributions (transaction_id, space_id, user_id, source)
  values (p_transaction_id, target.space_id, p_user_id,
    case when p_user_id is null then 'rejected' else 'manual' end
      ::public.contribution_source)
  on conflict (transaction_id) do update
  set space_id = excluded.space_id, user_id = excluded.user_id,
    source = excluded.source, created_at = clock_timestamp();

  delete from public.contributions c
  using public.transactions t
  where t.id = c.transaction_id
    and c.space_id = target.space_id
    and c.source = 'auto'
    and t.signature = target.signature;
  perform private.match_contributions(target.space_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Agreeing on a plan
-- ---------------------------------------------------------------------------

-- The first budget month a new plan (or none, without p_due_day) can be in
-- force: this one while its transfers are still to come, under the plan in
-- force as under the new one; else the next.
create function private.contribution_start(
  p_space_id uuid,
  p_due_day integer,
  p_today date
)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (
      select 1
      from (
        select p_due_day as due_day where p_due_day is not null
        union all
        select p.due_day from private.contribution_plan_at(s.id, m.month) p
      ) x
      where p_today > private.contribution_due_on(
        m.month, s.budget_month_start_day, x.due_day)
    ) then (m.month + interval '1 month')::date
    else m.month
  end
  from public.spaces s
  cross join lateral (
    select public.budget_month_of(p_today, s.budget_month_start_day) as month
  ) m
  where s.id = p_space_id;
$$;

-- Applies an agreed plan ({mode, need_cents, computed_cents, currency,
-- due_day, shares}) or its end ({deleted: true}). It replaces what was
-- planned for later; who left meanwhile has no share.
create function private.set_contribution_plan_now(
  p_space_id uuid,
  p_payload jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  deleted boolean := coalesce((p_payload ->> 'deleted')::boolean, false);
  starts date := private.contribution_start(
    p_space_id, (p_payload ->> 'due_day')::integer, current_date);
begin
  delete from public.contribution_plans
  where space_id = p_space_id and valid_from >= starts;

  if deleted then
    insert into public.contribution_plans (space_id, valid_from)
    select p_space_id, starts
    where exists (select 1 from private.contribution_plan_at(p_space_id, starts));
  else
    insert into public.contribution_plans (space_id, valid_from, mode,
      need_cents, computed_cents, currency, due_day, shares)
    values (
      p_space_id, starts,
      (p_payload ->> 'mode')::public.contribution_mode,
      (p_payload ->> 'need_cents')::bigint,
      (p_payload ->> 'computed_cents')::bigint,
      p_payload ->> 'currency',
      (p_payload ->> 'due_day')::integer,
      (
        select coalesce(jsonb_object_agg(x.key, x.value), '{}')
        from jsonb_each(p_payload -> 'shares') x
        join public.space_members m
          on m.space_id = p_space_id and m.user_id::text = x.key
      )
    );
  end if;
  perform private.match_contributions(p_space_id);
end;
$$;

-- Asks the members of a shared space for a plan, or for its end. It replaces
-- the proposal they were still looking at.
create function private.request_contributions(
  p_space_id uuid,
  p_payload jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.space_requests
  set status = 'cancelled', decided_at = now(),
    decided_by = (select auth.uid())
  where space_id = p_space_id
    and kind = 'contribution_plan'
    and status = 'pending';
  perform private.request_change(p_space_id, 'contribution_plan', p_payload);
end;
$$;

-- Proposes who pays what each month to the joint account of a shared space.
-- p_shares ({user_id: cents} adding up to the need) only counts in mode
-- custom; the other modes compute them, and incomes must all be known and
-- shown.
create function public.propose_contributions(
  p_space_id uuid,
  p_mode public.contribution_mode,
  p_need_cents bigint,
  p_due_day integer,
  p_shares jsonb default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  shares jsonb := p_shares;
begin
  if not private.is_shared(p_space_id)
    or not public.is_space_member(p_space_id)
  then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if p_mode is null
    or p_need_cents is null or p_need_cents <= 0
    or p_due_day is null or p_due_day not between 1 and 31
  then
    raise exception 'contributions need a mode, an amount and a day'
      using errcode = '22023';
  end if;

  if p_mode = 'custom' then
    if p_shares is null or jsonb_typeof(p_shares) <> 'object' or exists (
      select 1 from jsonb_each_text(p_shares) x
      where x.value is null
        or x.value !~ '^[0-9]{1,15}$'
        or not exists (
          select 1 from public.space_members m
          where m.space_id = p_space_id and m.user_id::text = x.key
        )
    ) or (select sum(x.value::numeric) from jsonb_each_text(p_shares) x)
      is distinct from p_need_cents
    then
      raise exception 'the shares must be members'' parts adding up to the need'
        using errcode = '22023';
    end if;
  else
    if p_mode = 'income_ratio' and not coalesce((
      select bool_and(p.income_visible and p.monthly_income_cents is not null)
        and sum(p.monthly_income_cents) > 0
      from public.space_members m
      join public.profiles p on p.id = m.user_id
      where m.space_id = p_space_id
    ), false) then
      raise exception 'every member must show their income first'
        using errcode = '22023';
    end if;
    shares := private.contribution_shares(p_space_id, p_mode, p_need_cents);
  end if;

  perform private.request_contributions(p_space_id, jsonb_build_object(
    'mode', p_mode,
    'need_cents', p_need_cents,
    'computed_cents', (
      select coalesce(sum(n.amount_cents), 0)::bigint
      from public.contribution_need(
        p_space_id, private.current_budget_month(p_space_id)) n
    ),
    'currency', private.space_currency(p_space_id),
    'due_day', p_due_day,
    'shares', shares
  ));
end;
$$;

-- Proposes to ask for no contribution any more.
create function public.stop_contributions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_shared(p_space_id)
    or not public.is_space_member(p_space_id)
  then
    raise exception 'space not found' using errcode = '42501';
  end if;
  perform private.request_contributions(p_space_id, '{"deleted": true}');
end;
$$;

-- Same contract, with the contributions.
create or replace function private.request_previous(
  p_space_id uuid,
  p_kind public.space_request_kind,
  p_payload jsonb
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  case p_kind
  when 'combined_view' then
    select jsonb_build_object('enabled', s.combined_view) into result
    from public.spaces s where s.id = p_space_id;
  when 'expense_mode' then
    select jsonb_build_object('mode', s.shared_expense_mode) into result
    from public.spaces s where s.id = p_space_id;
  when 'expense_split' then
    select jsonb_build_object('split', s.expense_split) into result
    from public.spaces s where s.id = p_space_id;
  when 'budget' then
    select jsonb_build_object(
      'category_id', b.category_id,
      'amount_cents', v.amount_cents,
      'rollover', v.rollover,
      'currency', b.currency
    ) into result
    from public.budgets b
    cross join lateral (
      select bv.amount_cents, bv.rollover
      from public.budget_versions bv
      where bv.budget_id = b.id
        and bv.valid_from <= private.current_budget_month(p_space_id)
      order by bv.valid_from desc
      limit 1
    ) v
    where b.space_id = p_space_id
      and b.category_id is not distinct from
        (p_payload ->> 'category_id')::uuid
      and v.amount_cents is not null;
    result := coalesce(result, jsonb_build_object(
      'category_id', p_payload -> 'category_id', 'deleted', true,
      'currency', private.space_currency(p_space_id)));
  when 'provision' then
    select jsonb_build_object(
      'provision_id', p.id,
      'name', p.name,
      'amount_cents', p.amount_cents,
      'currency', p.currency,
      'category_id', p.category_id,
      'due_dates', (
        select jsonb_agg(make_date(2000, d.due_month, d.due_day)
          order by d.due_month)
        from public.provision_due_dates d where d.provision_id = p.id
      )
    ) into result
    from public.provisions p
    where p.id = (p_payload ->> 'provision_id')::uuid
      and p.space_id = p_space_id;
  when 'rule' then
    select jsonb_build_object(
      'pattern', r.pattern, 'category_id', r.category_id
    ) into result
    from public.categorization_rules r
    where r.id = (p_payload ->> 'rule_id')::uuid
      and r.space_id = p_space_id;
  when 'contribution_plan' then
    select case when p.mode is null then null else jsonb_build_object(
      'mode', p.mode,
      'need_cents', p.need_cents,
      'computed_cents', p.computed_cents,
      'currency', p.currency,
      'due_day', p.due_day,
      'shares', p.shares
    ) end into result
    from public.contribution_plans p
    where p.space_id = p_space_id
    order by p.valid_from desc
    limit 1;
    result := coalesce(result, '{"deleted": true}');
  end case;
  return result;
end;
$$;

-- Same contract, with the contributions.
create or replace function private.apply_payload(
  p_space_id uuid,
  p_kind public.space_request_kind,
  p_payload jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  deleted boolean := coalesce((p_payload ->> 'deleted')::boolean, false);
  target uuid;
  due_dates date[];
begin
  case p_kind
  when 'combined_view' then
    update public.spaces
    set combined_view = (p_payload ->> 'enabled')::boolean
    where id = p_space_id;
  when 'expense_mode' then
    update public.spaces
    set shared_expense_mode =
      (p_payload ->> 'mode')::public.shared_expense_mode
    where id = p_space_id;
  when 'expense_split' then
    update public.spaces
    set expense_split = case
      when jsonb_typeof(p_payload -> 'split') = 'object'
        then p_payload -> 'split' end
    where id = p_space_id;
  when 'budget' then
    if deleted then
      select b.id into target from public.budgets b
      where b.space_id = p_space_id
        and b.category_id is not distinct from
          (p_payload ->> 'category_id')::uuid;
      if target is not null then
        perform private.delete_budget_now(target);
      end if;
      return null;
    end if;
    perform private.set_budget_now(
      p_space_id,
      (p_payload ->> 'category_id')::uuid,
      (p_payload ->> 'amount_cents')::bigint,
      coalesce((p_payload ->> 'rollover')::boolean, false)
    );
  when 'provision' then
    target := (p_payload ->> 'provision_id')::uuid;
    if deleted then
      if exists (select 1 from public.provisions where id = target) then
        perform private.delete_provision_now(target);
      end if;
      return null;
    end if;
    select array_agg(d::date) into due_dates
    from jsonb_array_elements_text(p_payload -> 'due_dates') d;
    if exists (
      select 1 from public.provisions
      where id = target and space_id = p_space_id
    ) then
      perform private.update_provision_now(
        target, p_payload ->> 'name', (p_payload ->> 'amount_cents')::bigint,
        (p_payload ->> 'category_id')::uuid, due_dates,
        (p_payload ->> 'source_transaction_id')::uuid
      );
      return null;
    end if;
    return private.create_provision_now(
      p_space_id, p_payload ->> 'name', (p_payload ->> 'amount_cents')::bigint,
      (p_payload ->> 'category_id')::uuid, due_dates,
      (p_payload ->> 'source_transaction_id')::uuid
    );
  when 'rule' then
    if deleted then
      if exists (
        select 1 from public.categorization_rules
        where id = (p_payload ->> 'rule_id')::uuid
      ) then
        perform private.delete_categorization_rule_now(
          (p_payload ->> 'rule_id')::uuid);
      end if;
      return null;
    end if;
    return private.create_categorization_rule_now(
      p_space_id, p_payload ->> 'pattern', (p_payload ->> 'category_id')::uuid
    );
  when 'contribution_plan' then
    perform private.set_contribution_plan_now(p_space_id, p_payload);
  end case;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Leaving the space, or the app
-- ---------------------------------------------------------------------------

-- Who leaves a space owes it nothing more: their share goes away from the
-- first month whose transfers are still to come. The others keep theirs, and
-- the app proposes to divide the need again.
create function private.forget_contribution_share()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  starts date := private.contribution_start(old.space_id, null, current_date);
begin
  -- Nothing left to write to when the space itself goes.
  if starts is null then
    return null;
  end if;
  insert into public.contribution_plans (space_id, valid_from, mode,
    need_cents, computed_cents, currency, due_day, shares)
  select p.space_id, starts, p.mode, p.need_cents, p.computed_cents,
    p.currency, p.due_day, p.shares
  from private.contribution_plan_at(old.space_id, starts) p
  where p.valid_from < starts and p.shares ? old.user_id::text;
  update public.contribution_plans p
  set shares = p.shares - old.user_id::text
  where p.space_id = old.space_id and p.valid_from >= starts;
  return null;
end;
$$;

create trigger space_members_forget_contribution_share
after delete on public.space_members
for each row execute function private.forget_contribution_share();

-- An id taken out of what a request says ({"split": {user_id: percent}} or
-- {"shares": {user_id: cents}}); the others keep their parts.
create or replace function private.split_without(p_state jsonb, p_user_id uuid)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case
    when p_state -> 'split' ? p_user_id::text then
      jsonb_set(p_state, '{split}', coalesce(
        nullif((p_state -> 'split') - p_user_id::text, '{}'), 'null'))
    when p_state -> 'shares' ? p_user_id::text then
      p_state #- array['shares', p_user_id::text]
    else p_state
  end;
$$;

-- Same contract; the plans and the requests about them forget the id too.
create or replace function public.prepare_account_deletion(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  banks text[] := array(
    select distinct c.institution_name from public.bank_connections c
    where c.owner_id = p_user_id
    order by 1
  );
begin
  -- Not while one of these banks syncs (see bank_ingest_transactions).
  perform pg_advisory_xact_lock(
    hashtext('bank_ingest_transactions'), hashtext(b.name)
  )
  from unnest(banks) as b (name);

  perform private.leave_space_as(p_user_id, m.space_id)
  from public.space_members m
  join public.spaces s on s.id = m.space_id and s.kind = 'shared'
  where m.user_id = p_user_id;

  perform private.forget_member_expenses(p_user_id, x.space_id)
  from (
    select e.space_id from public.shared_expenses e
    where e.payer_id = p_user_id
    union
    select e.space_id
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
    where s.user_id = p_user_id
    union
    select x.space_id from public.settlements x
    where p_user_id in (x.from_user, x.to_user)
  ) x;

  -- The words of a bank (see label_noise) are measured again without
  -- their labels, and forgotten when nobody uses the bank any more: theirs
  -- also come from the banks they had unlinked.
  delete from public.bank_connections where owner_id = p_user_id;
  perform private.recategorize_signatures(private.refresh_signatures(b.name))
  from unnest(banks) as b (name);
  delete from private.label_noise w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );
  delete from private.label_context w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );
  delete from private.label_reference_lines w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );

  update public.spaces s
  set expense_split = nullif(s.expense_split - p_user_id::text, '{}')
  where s.expense_split ? p_user_id::text;
  update public.contribution_plans p
  set shares = p.shares - p_user_id::text
  where p.shares ? p_user_id::text;
  update public.space_requests r
  set payload = private.split_without(r.payload, p_user_id),
      previous = private.split_without(r.previous, p_user_id)
  where r.payload -> 'split' ? p_user_id::text
    or r.previous -> 'split' ? p_user_id::text
    or r.payload -> 'shares' ? p_user_id::text
    or r.previous -> 'shares' ? p_user_id::text;
  update public.notifications n
  set payload = jsonb_set(n.payload, '{author_name}', 'null')
  from public.space_requests r
  where r.id = n.request_id and r.created_by = p_user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reminders
-- ---------------------------------------------------------------------------

-- contribution_missing : month (the key of the budget month), due_on,
--                        currency, expected_cents, received_cents

alter table public.notification_settings
  add column contribution_reminders boolean not null default true;
grant update (contribution_reminders)
on public.notification_settings to authenticated;

-- One reminder a month, for each member of each space.
create unique index notifications_once_per_contribution
  on public.notifications (space_id, user_id, (payload ->> 'month'))
  where kind = 'contribution_missing';

-- Removes the unread reminders of what arrived, or is not asked any more.
create function private.forget_contribution_reminders(p_space_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.notifications n
  where n.space_id = p_space_id
    and n.kind = 'contribution_missing'
    and n.read_at is null
    and not exists (
      select 1
      from private.contribution_months_at(p_space_id, current_date) x
      where x.user_id = n.user_id
        and x.month::text = n.payload ->> 'month'
        and x.is_late
    );
$$;

-- Reminds the members whose contribution is late: the one of this month, or of
-- the one before, which may only be late once it ended.
create function private.remind_contributions(p_today date)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (user_id, space_id, kind, payload)
  select m.user_id, m.space_id, 'contribution_missing',
    jsonb_build_object(
      'month', x.month,
      'due_on', x.due_on,
      'currency', x.currency,
      'expected_cents', x.expected_cents,
      'received_cents', x.received_cents
    )
  from public.spaces s
  cross join lateral private.contribution_months_at(s.id, p_today) x
  join public.space_members m
    on m.space_id = s.id and m.user_id = x.user_id
  join public.notification_settings o
    on o.user_id = m.user_id and o.contribution_reminders
  where s.kind = 'shared'
    and x.is_late
    and x.month >= public.budget_month_of(p_today, s.budget_month_start_day)
      - interval '1 month'
  on conflict do nothing;
$$;

-- Same contract, with the contributions.
create or replace function private.run_daily_notifications()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    perform private.remind_consents();
  exception when others then
    raise warning 'consent reminders not written: %', sqlstate;
  end;
  begin
    perform private.remind_contributions(current_date);
  exception when others then
    raise warning 'contribution reminders not written: %', sqlstate;
  end;
  begin
    delete from public.notifications
    where created_at < now() - interval '90 days';
  exception when others then
    raise warning 'old notifications not purged: %', sqlstate;
  end;
  perform private.request_push();
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges, RLS and realtime
-- ---------------------------------------------------------------------------

alter table public.contribution_plans enable row level security;
alter table public.contributions enable row level security;

create policy contribution_plans_select_member on public.contribution_plans
for select to authenticated
using (public.is_space_member(space_id));

create policy contributions_select_member on public.contributions
for select to authenticated
using (public.is_space_member(space_id));

revoke all on public.contribution_plans, public.contributions
from anon, authenticated;
grant select on public.contribution_plans, public.contributions
to authenticated;

revoke execute on function
  private.contribution_due_on(date, integer, integer),
  private.contribution_plan_at(uuid, date),
  private.contribution_covers(bigint, bigint),
  private.contribution_shares(uuid, public.contribution_mode, bigint),
  private.contribution_ledger(uuid),
  private.working_days_after(date, integer),
  private.contribution_months_at(uuid, date),
  private.unknown_transfers(uuid),
  private.contribution_guesses(uuid),
  private.match_contributions(uuid),
  private.contribution_start(uuid, integer, date),
  private.set_contribution_plan_now(uuid, jsonb),
  private.request_contributions(uuid, jsonb),
  private.forget_contribution_share(),
  private.forget_contribution_reminders(uuid),
  private.remind_contributions(date)
from public, anon, authenticated;

revoke execute on function
  public.contribution_need(uuid, date),
  public.contribution_months(uuid),
  public.contribution_transfers(uuid),
  public.set_contribution(uuid, uuid),
  public.propose_contributions(
    uuid, public.contribution_mode, bigint, integer, jsonb),
  public.stop_contributions(uuid)
from public, anon;

grant execute on function
  public.contribution_need(uuid, date),
  public.contribution_months(uuid),
  public.contribution_transfers(uuid),
  public.set_contribution(uuid, uuid),
  public.propose_contributions(
    uuid, public.contribution_mode, bigint, integer, jsonb),
  public.stop_contributions(uuid)
to authenticated;

alter publication supabase_realtime add table
  public.contribution_plans, public.contributions;

-- The transfers that are already there.
select private.match_contributions(s.id)
from public.spaces s where s.kind = 'shared';
