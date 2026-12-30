-- Faster reads: what the app asks at every refresh went past the 8 seconds a
-- statement of `authenticated` gets, so the refresh failed.
--
-- Nothing changes in what anyone reads. What changes is how often the rules
-- are worked out:
-- * Who the caller is with is worked out once per statement (their spaces,
--   the accounts of these spaces, the accounts shown to them), not once per
--   row: the policies of `accounts`, `transactions`, `transaction_splits`,
--   `categories` and `shared_expenses` compare a column with these lists.
-- * What links two transactions (a card line that repeats a line, the other
--   leg of a transfer) is read by a join on `private.transaction_links`, not
--   by three function calls per row. The functions stay: they answer for the
--   rows the caller cannot read themselves, and for who calls them directly.
-- * `month_summaries` and `budget_progress` read the flows once for all
--   their months, not once per month (and per budget).
--
-- Measured by `supabase/tests/local/bench.mjs` (PGlite, slower than a real
-- server; the second column on a busier machine; 7 accounts, 4 074
-- transactions over 26 months, 4 283 parts, as a member of a personal and of a
-- shared space), in milliseconds:
--
--                                      before    after
--   v_transactions                       4048      818
--   v_budget_flows                       4592      563
--   transaction_splits                   2916      215
--   categories                             26       82
--   recurring_series, personal            255      217
--   month_summary, personal              1864      366
--   month_summaries (25), personal      46563     1507
--   balance_header, personal              286      432
--   budget_progress, personal           50526      984
--   recurring_series, shared               37       41
--   month_summary, shared                2358      292
--   month_summaries (25), shared        20414      482
--   balance_header, shared                 71      211
--   budget_progress, shared             27802      477
--
-- The same script, with `--rows`, writes what every one of these queries
-- answers to each of the two members: the answers before and after this
-- migration are the same.

-- ---------------------------------------------------------------------------
-- Who the caller is with, once per statement
-- ---------------------------------------------------------------------------

-- The spaces of the caller. Compared with `= any ((select ...))`, the list
-- is read once per statement.
create function public.own_space_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(m.space_id), '{}'::uuid[])
  from public.space_members m
  where m.user_id = (select auth.uid());
$$;

-- The accounts of the spaces of the caller (`is_account_member`).
create function public.member_account_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(a.id), '{}'::uuid[])
  from public.accounts a
  where a.owner_space_id in (
    select m.space_id from public.space_members m
    where m.user_id = (select auth.uid())
  );
$$;

-- The accounts another member shows a space of the caller: in full
-- (`account_shared_level` is 'full') or at any level (it is not null).
create function public.shown_account_ids(p_in_full boolean)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(distinct v.account_id), '{}'::uuid[])
  from public.account_visibilities v
  where (not p_in_full or v.level = 'full')
    and v.space_id in (
      select m.space_id from public.space_members m
      where m.user_id = (select auth.uid())
    );
$$;

-- The transactions shared in a space of the caller (`sees_shared_expense`).
create function public.shared_transaction_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(e.transaction_id), '{}'::uuid[])
  from public.shared_expenses e
  where e.space_id in (
    select m.space_id from public.space_members m
    where m.user_id = (select auth.uid())
  );
$$;

-- The categories of the other spaces the caller reads: those of a space that
-- shows them an account in full (`sees_space_details`) which name, by
-- themselves or by a subcategory, a part of a transaction shown to them
-- (`names_shown_transaction`).
create function public.shown_category_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select k.id
  from public.categories k
  where k.space_id in (
      select a.owner_space_id from public.accounts a
      where a.id = any ((select public.shown_account_ids(true))::uuid[])
    )
    and exists (
      select 1
      from public.categories c
      join public.transaction_splits s on s.category_id = c.id
      join public.transactions t on t.id = s.transaction_id
      where (c.id = k.id or c.parent_id = k.id)
        and t.mirror_of is null
        and t.account_id = any ((select public.shown_account_ids(true))::uuid[])
    );
$$;

revoke execute on function
  public.own_space_ids(),
  public.member_account_ids(),
  public.shown_account_ids(boolean),
  public.shared_transaction_ids(),
  public.shown_category_ids()
from public, anon;

grant execute on function
  public.own_space_ids(),
  public.member_account_ids(),
  public.shown_account_ids(boolean),
  public.shared_transaction_ids(),
  public.shown_category_ids()
to authenticated, service_role;

-- The parts of a space are read by space (flows of a month, of a budget).
create index transaction_splits_space_id_idx
  on public.transaction_splits (space_id);

-- ---------------------------------------------------------------------------
-- What links two transactions, by a join
-- ---------------------------------------------------------------------------

-- For every transaction the caller reads (all of them for the server, which
-- has no caller; none for a token of the app that names nobody), what the columns they cannot read say:
-- * is_mirror: `is_card_mirror`;
-- * readable: `can_see_transaction`;
-- * visible_pair_id: `visible_transfer_pair`;
-- * shown_as_transfer: `shown_as_transfer`.
-- Read with the rights of its owner, since the caller reads neither
-- `mirror_of` nor `transfer_pair_id`; it shows the rows the policy of
-- `transactions` shows, nothing more. Nobody reaches it by its name: the
-- schema is closed.
create view private.transaction_links
as
select
  t.id,
  t.mirror_of is not null as is_mirror,
  (
    t.account_id = any ((select public.member_account_ids())::uuid[])
    or (
      t.mirror_of is null
      and t.account_id = any ((select public.shown_account_ids(true))::uuid[])
    )
  ) as readable,
  case
    when t.transfer_pair_id is null then null
    when (select auth.uid()) is null then t.transfer_pair_id
    when p.account_id = any ((select public.member_account_ids())::uuid[])
      or (
        p.mirror_of is null
        and p.account_id = any ((select public.shown_account_ids(true))::uuid[])
      )
      then t.transfer_pair_id
    when exists (
      select 1 from public.shared_expenses e
      where e.transaction_id = t.transfer_pair_id
        and e.space_id = any ((select public.own_space_ids())::uuid[])
    ) then t.transfer_pair_id
  end as visible_pair_id,
  (
    t.transfer_pair_id is not null
    and (
      t.account_id = any ((select public.member_account_ids())::uuid[])
      or (
        t.mirror_of is null
        and t.account_id = any ((select public.shown_account_ids(true))::uuid[])
      )
    )
    and exists (
      select 1
      from public.transaction_splits s
      join public.categories c on c.id = s.category_id
      where s.transaction_id = t.id and c.system_kind = 'transfer'
    )
  ) as shown_as_transfer
from public.transactions t
left join public.transactions p on p.id = t.transfer_pair_id
where ((select auth.uid()) is null and current_user <> 'authenticated')
  or t.account_id = any ((select public.member_account_ids())::uuid[])
  or (
    t.mirror_of is null
    and t.account_id = any ((select public.shown_account_ids(true))::uuid[])
  )
  or t.id = any ((select public.shared_transaction_ids())::uuid[]);

revoke all on private.transaction_links from public, anon, authenticated;
grant select on private.transaction_links to authenticated, service_role;

-- The same rows under a name the functions that run with the rights of the
-- caller can write: they cannot name what is in the closed schema.
create view public.v_transaction_links
with (security_invoker = true)
as
select l.id, l.is_mirror, l.readable, l.visible_pair_id, l.shown_as_transfer
from private.transaction_links l;

revoke all on public.v_transaction_links from public, anon, authenticated;
grant select on public.v_transaction_links to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The policies: the same rules, compared with the lists
-- ---------------------------------------------------------------------------

-- `is_space_member(owner_space_id) or account_shared_level(id) is not null`.
drop policy accounts_select_visible on public.accounts;
create policy accounts_select_visible on public.accounts
for select to authenticated
using (
  owner_space_id = any ((select public.own_space_ids())::uuid[])
  or id = any ((select public.shown_account_ids(false))::uuid[])
);

-- `is_space_member(space_id)`.
drop policy shared_expenses_select_member on public.shared_expenses;
create policy shared_expenses_select_member on public.shared_expenses
for select to authenticated
using (space_id = any ((select public.own_space_ids())::uuid[]));

-- `(can_see_account(account_id) and (mirror_of is null or
-- is_account_member(account_id))) or sees_shared_expense(id)`: an account is
-- seen by the members of its space and by who it is shown to in full.
drop policy transactions_select_visible on public.transactions;
create policy transactions_select_visible on public.transactions
for select to authenticated
using (
  account_id = any ((select public.member_account_ids())::uuid[])
  or (
    mirror_of is null
    and account_id = any ((select public.shown_account_ids(true))::uuid[])
  )
  or id = any ((select public.shared_transaction_ids())::uuid[])
);

-- `can_see_transaction(transaction_id) or (is_space_member(space_id) and
-- sees_shared_expense(transaction_id))`.
drop policy transaction_splits_select_visible on public.transaction_splits;
create policy transaction_splits_select_visible on public.transaction_splits
for select to authenticated
using (
  exists (
    select 1 from private.transaction_links l
    where l.id = transaction_splits.transaction_id and l.readable
  )
  or (
    space_id = any ((select public.own_space_ids())::uuid[])
    and exists (
      select 1 from public.shared_expenses e
      where e.transaction_id = transaction_splits.transaction_id
        and e.space_id = any ((select public.own_space_ids())::uuid[])
    )
  )
);

-- `is_space_member(space_id) or (sees_space_details(space_id) and
-- names_shown_transaction(id))`.
drop policy categories_select_visible on public.categories;
create policy categories_select_visible on public.categories
for select to authenticated
using (
  space_id = any ((select public.own_space_ids())::uuid[])
  or id in (select public.shown_category_ids())
);

-- ---------------------------------------------------------------------------
-- The views
-- ---------------------------------------------------------------------------

-- Same columns, same rows.
create or replace view public.v_transactions
with (security_invoker = true)
as
select
  t.id,
  t.account_id,
  coalesce(a.owner_space_id, e.space_id) as space_id,
  t.booked_at,
  t.value_at,
  t.amount_cents,
  t.currency,
  t.raw_label,
  t.normalized_label,
  t.counterparty,
  t.status,
  case
    when l.id is not null then
      coalesce(l.visible_pair_id, case when l.shown_as_transfer then t.id end)
    else coalesce(
      public.visible_transfer_pair(t.id),
      case when public.shown_as_transfer(t.id) then t.id end
    )
  end as transfer_pair_id,
  s.split_count,
  case when s.split_count = 1 then s.category_id end as category_id,
  coalesce(s.manual, false) as manually_categorized,
  t.version,
  e.space_id as shared_space_id,
  e.payer_id as paid_by
from public.transactions t
left join private.transaction_links l on l.id = t.id
left join public.accounts a on a.id = t.account_id
left join public.shared_expenses e on e.transaction_id = t.id
left join lateral (
  select
    count(*)::integer as split_count,
    min(x.category_id::text)::uuid as category_id,
    bool_or(x.source = 'manual') as manual
  from public.transaction_splits x
  where x.transaction_id = t.id
) s on true
where not coalesce(l.is_mirror, public.is_card_mirror(t.id))
  and (a.id is not null or e.transaction_id is not null);

-- Same columns, same rows.
create or replace view public.v_budget_flows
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
  end)::public.budget_flow as flow,
  pm.provision_id
from public.transaction_splits s
join public.transactions t on t.id = s.transaction_id
left join private.transaction_links l on l.id = t.id
left join public.accounts a on a.id = t.account_id
join public.categories c on c.id = s.category_id
left join public.transactions p
  on c.system_kind = 'transfer'
  and p.id = case
    when l.id is not null then l.visible_pair_id
    else public.visible_transfer_pair(t.id)
  end
left join public.accounts pa on pa.id = p.account_id
left join public.provision_matches pm
  on pm.transaction_id = t.id and pm.kind <> 'rejected'
where not coalesce(l.is_mirror, public.is_card_mirror(t.id))
  and (
    a.kind = 'checking'
    or exists (
      select 1 from public.shared_expenses e
      where e.transaction_id = t.id and e.space_id = s.space_id
    )
  );

-- Same contract.
create or replace function public.recurring_series(p_space_id uuid)
returns table (
  signature text,
  account_id uuid,
  currency text,
  amount_cents bigint,
  last_booked_on date,
  next_due_on date,
  expected boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day,
      public.budget_month_of(current_date, s.budget_month_start_day)
        as current_month
    from public.spaces s
    where s.id = p_space_id
  ),
  recent as (
    select t.id, t.signature, t.account_id, t.currency, t.amount_cents,
      t.booked_at, sign(t.amount_cents) as direction,
      public.budget_month_of(t.booked_at, sp.start_day) as month,
      sp.current_month
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    left join public.v_transaction_links l on l.id = t.id
    cross join space sp
    where a.owner_space_id = p_space_id
      and a.kind = 'checking'
      and t.signature is not null
      and t.amount_cents <> 0
      and t.booked_at >= public.budget_month_start(
        (sp.current_month - interval '3 months')::date, sp.start_day)
      and not coalesce(l.is_mirror, public.is_card_mirror(t.id))
      and case
        when l.id is not null then l.visible_pair_id
        else public.visible_transfer_pair(t.id)
      end is null
      and not exists (
        select 1 from public.provision_matches m
        where m.transaction_id = t.id and m.kind <> 'rejected'
      )
  ),
  series as (
    select r.signature, r.direction, r.currency
    from recent r
    where r.month < r.current_month
    group by r.signature, r.direction, r.currency
    having count(*) = 3 and count(distinct r.month) = 3
  ),
  latest as (
    select distinct on (r.signature, r.direction, r.currency) r.*
    from recent r
    join series s
      on s.signature = r.signature
      and s.direction = r.direction
      and s.currency = r.currency
    where r.month < r.current_month
    order by r.signature, r.direction, r.currency, r.booked_at desc, r.id desc
  )
  select l.signature, l.account_id, l.currency, l.amount_cents, l.booked_at,
    (l.booked_at + interval '1 month')::date,
    not exists (
      select 1 from recent r
      where r.signature = l.signature
        and r.direction = l.direction
        and r.currency = l.currency
        and r.month = l.current_month
    )
    and (l.booked_at + interval '1 month')::date
      < public.budget_month_start(
        (l.current_month + interval '1 month')::date, sp.start_day)
  from latest l
  cross join space sp
  order by abs(l.amount_cents) desc, l.signature;
$$;

-- ---------------------------------------------------------------------------
-- Several months in one pass
-- ---------------------------------------------------------------------------

-- What each provision of a space sets aside in each budget month from the
-- one of p_from to the one of p_until: the rows of `provision_shares` for
-- each of them, which a test compares. The occurrences are worked out once,
-- for the last month: those of an earlier month are the same ones, less
-- later ones whose cycle has not started in that month.
create function public.provision_shares_between(
  p_space_id uuid,
  p_from date,
  p_until date
)
returns table (
  month date,
  provision_id uuid,
  category_id uuid,
  top_category_id uuid,
  currency text,
  share_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  select m.month::date, o.provision_id, o.category_id,
    coalesce(c.parent_id, c.id), o.currency,
    sum(
      public.provision_reserve(
        o.amount_cents, o.cycle_start, o.cycle_months, m.month::date)
      - public.provision_reserve(
        o.amount_cents, o.cycle_start, o.cycle_months,
        (m.month - interval '1 month')::date)
    )::bigint
  from public.provision_occurrence_states(p_space_id, p_until) o
  join generate_series(
    date_trunc('month', p_from::timestamp),
    date_trunc('month', p_until::timestamp),
    interval '1 month'
  ) as m(month)
    on m.month::date between o.cycle_start and o.due_month
  left join public.categories c on c.id = o.category_id
  group by m.month::date, o.provision_id, o.category_id,
    coalesce(c.parent_id, c.id), o.currency;
$$;

revoke execute on function public.provision_shares_between(uuid, date, date)
from public, anon;

grant execute on function public.provision_shares_between(uuid, date, date)
to authenticated;

-- Same contract: the rows of `month_summary` for each month, which a test
-- compares. The flows of all the months are read once and sorted by budget
-- month: `budget_month_of` gives a date the month whose bounds hold it.
create or replace function public.month_summaries(
  p_space_id uuid,
  p_until date,
  p_months integer
)
returns table (
  month date,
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
  with months as materialized (
    select m.month::date as month, s.budget_month_start_day as start_day
    from public.spaces s
    cross join generate_series(
      date_trunc('month', p_until::timestamp)
        - make_interval(months => least(greatest(p_months, 1), 36) - 1),
      date_trunc('month', p_until::timestamp),
      interval '1 month'
    ) as m(month)
    where s.id = p_space_id
  ),
  span as (
    select
      min(public.budget_month_start(mo.month, mo.start_day)) as starts_on,
      max(public.budget_month_start(
        (mo.month + interval '1 month')::date, mo.start_day)) - 1 as ends_on,
      min(mo.start_day) as start_day,
      min(mo.month) as first_month,
      max(mo.month) as last_month
    from months mo
  ),
  flows as materialized (
    select
      public.budget_month_of(f.booked_at, sp.start_day) as month,
      f.currency,
      sum(f.amount_cents) filter (where f.flow = 'income') as income_cents,
      sum(f.amount_cents)
        filter (where f.flow = 'expense' and f.provision_id is null)
        as expense_cents,
      sum(f.amount_cents) filter (where f.flow = 'savings') as savings_cents
    from public.v_budget_flows f
    cross join span sp
    where f.space_id = p_space_id
      and f.booked_at between sp.starts_on and sp.ends_on
    group by public.budget_month_of(f.booked_at, sp.start_day), f.currency
  ),
  shares as materialized (
    select x.month, x.currency, sum(x.share_cents)::bigint as cents
    from span sp
    cross join lateral public.provision_shares_between(
      p_space_id, sp.first_month, sp.last_month) x
    group by x.month, x.currency
  ),
  currencies as (
    select mo.month, a.currency
    from months mo
    cross join public.accounts a
    where a.owner_space_id = p_space_id and a.kind = 'checking'
    union
    select f.month, f.currency from flows f
    union
    select x.month, x.currency from shares x
  )
  select
    c.month,
    c.currency,
    coalesce(f.income_cents, 0)::bigint,
    (coalesce(-f.expense_cents, 0) + coalesce(x.cents, 0))::bigint,
    coalesce(-f.savings_cents, 0)::bigint
  from currencies c
  left join flows f on f.month = c.month and f.currency = c.currency
  left join shares x on x.month = c.month and x.currency = c.currency
  order by c.month, c.currency;
$$;

-- Same contract, same figures. The months a budget has lived through are
-- priced together: the flows are read once, then what is carried into the
-- month asked for is what the months since the last one that carried nothing
-- (no amount, or no rollover) left.
create or replace function public.budget_progress(p_space_id uuid, p_month date)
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
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day,
      date_trunc('month', p_month::timestamp)::date as target
    from public.spaces s
    where s.id = p_space_id
  ),
  -- Every month of every budget, from its first version to the month asked
  -- for, with the version that holds then.
  steps as materialized (
    select b.id as budget_id, b.category_id, b.currency, b.created_at,
      m.month::date as month, v.amount_cents, v.rollover
    from space sp
    join public.budgets b on b.space_id = p_space_id
    cross join lateral (
      select min(x.valid_from) as first_month
      from public.budget_versions x
      where x.budget_id = b.id
    ) f
    cross join lateral generate_series(
      f.first_month::timestamp, sp.target::timestamp, interval '1 month'
    ) as m(month)
    left join lateral (
      select x.amount_cents, x.rollover
      from public.budget_versions x
      where x.budget_id = b.id and x.valid_from <= m.month::date
      order by x.valid_from desc
      limit 1
    ) v on true
  ),
  span as (
    select min(s.month) as first_month from steps s
  ),
  flows as materialized (
    select
      public.budget_month_of(f.booked_at, sp.start_day) as month,
      f.currency, f.category_id, f.top_category_id,
      -sum(f.amount_cents) as cents
    from public.v_budget_flows f
    cross join space sp
    cross join span
    where f.space_id = p_space_id
      and f.flow = 'expense'
      and f.provision_id is null
      and f.booked_at
        between public.budget_month_start(span.first_month, sp.start_day)
        and public.budget_month_start(
          (sp.target + interval '1 month')::date, sp.start_day) - 1
    group by public.budget_month_of(f.booked_at, sp.start_day),
      f.currency, f.category_id, f.top_category_id
  ),
  shares as materialized (
    select x.month, x.currency, x.category_id, x.top_category_id,
      x.share_cents
    from space sp
    cross join span
    cross join lateral public.provision_shares_between(
      p_space_id, span.first_month, sp.target) x
  ),
  priced as materialized (
    select s.*,
      (
        coalesce((
          select sum(f.cents) from flows f
          where f.month = s.month
            and f.currency = s.currency
            and (
              s.category_id is null
              or s.category_id in (f.category_id, f.top_category_id)
            )
        ), 0)
        + coalesce((
          select sum(x.share_cents) from shares x
          where x.month = s.month
            and x.currency = s.currency
            and (
              s.category_id is null
              or s.category_id in (x.category_id, x.top_category_id)
            )
        ), 0)
      )::bigint as spent_cents
    from steps s
    where s.amount_cents is not null
  )
  select t.budget_id, t.category_id, t.currency, t.amount_cents, t.rollover,
    c.carried_cents, t.amount_cents + c.carried_cents, t.spent_cents
  from priced t
  cross join space sp
  cross join lateral (
    select coalesce(sum(p.amount_cents - p.spent_cents), 0)::bigint
      as carried_cents
    from priced p
    where p.budget_id = t.budget_id
      and p.month < t.month
      and p.month > coalesce((
        select max(r.month) from steps r
        where r.budget_id = t.budget_id
          and r.month < t.month
          and (r.amount_cents is null or not r.rollover)
      ), '-infinity'::date)
  ) c
  where t.month = sp.target
  order by t.created_at, t.budget_id;
$$;
