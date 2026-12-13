-- Milestone 5: provisions, recurring series and the balance header.
--
-- * A provision turns a yearly expense into a monthly charge. It has an
--   amount per due date and one or more due dates a year (one per calendar
--   month at most). Every due date is an occurrence; the cycle of an
--   occurrence runs from the budget month after the previous occurrence
--   (or the budget month the provision was created in) to the budget month
--   of the due date. Each month of the cycle sets aside an equal share:
--   after k of n months, floor(amount * k / n) is reserved, so the shares
--   add up to the amount exactly, and a provision created late spreads the
--   amount over the months left.
-- * An occurrence is settled by one real transaction, linked automatically
--   (label contains the provision's pattern, amount within its tolerance,
--   booked from the start of the cycle to the end of the budget month after
--   the due date; the closest to the due date wins) or by hand. A linked
--   transaction does not count in the budget: the monthly shares do, so the
--   expense is never counted twice.
-- * An occurrence stays reserved until it is settled, or until the end of
--   the budget month after its due date.
-- * A recurring series is a signature of a space (debits and credits apart)
--   with exactly one transaction in each of the three budget months before
--   the current one. It is expected again one month after its last
--   transaction, for the amount of that transaction.
-- * The balance header: Solde (current accounts, expected balance when the
--   bank gives one), Réservé (provisions), Disponible = Solde − Réservé −
--   recurring debits still expected this budget month; the month end
--   balance adds the recurring credits still expected and takes away the
--   recurring debits.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.provisions (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 50),
  -- The amount of each occurrence.
  amount_cents bigint not null check (amount_cents > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  category_id uuid references public.categories (id) on delete set null,
  -- A normalized label fragment; no automatic link when null.
  match_pattern text
    check (match_pattern is null or length(match_pattern) between 1 and 100),
  -- How far (in percent of the amount) a linked transaction can be.
  match_tolerance_percent integer not null default 10
    check (match_tolerance_percent between 0 and 100),
  -- The budget month key the provision starts setting aside in.
  starts_on date not null check (extract(day from starts_on) = 1),
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index provisions_space_id_idx on public.provisions (space_id);
create index provisions_category_id_idx on public.provisions (category_id);

create trigger provisions_set_updated_at
before update on public.provisions
for each row execute function public.set_updated_at();

-- The due dates of a provision, every year.
create table public.provision_due_dates (
  provision_id uuid not null references public.provisions (id)
    on delete cascade,
  due_month smallint not null check (due_month between 1 and 12),
  due_day smallint not null check (due_day between 1 and 31),
  primary key (provision_id, due_month)
);

create type public.provision_match_kind as enum ('auto', 'manual', 'rejected');

-- The transaction settling an occurrence (due_on) of a provision; a
-- rejected row keeps an unlinked transaction from being linked again
-- automatically.
create table public.provision_matches (
  transaction_id uuid not null references public.transactions (id)
    on delete cascade,
  provision_id uuid not null references public.provisions (id)
    on delete cascade,
  due_on date not null,
  kind public.provision_match_kind not null,
  created_at timestamptz not null default now(),
  primary key (transaction_id, provision_id)
);

create unique index provision_matches_one_per_transaction
  on public.provision_matches (transaction_id) where kind <> 'rejected';
create unique index provision_matches_one_per_occurrence
  on public.provision_matches (provision_id, due_on) where kind <> 'rejected';
create index provision_matches_provision_id_idx
  on public.provision_matches (provision_id);

-- ---------------------------------------------------------------------------
-- Occurrences and shares
-- ---------------------------------------------------------------------------

-- How many months from the month of p_from to the month of p_to.
create function public.months_between(p_from date, p_to date)
returns integer
language sql
immutable
parallel safe
set search_path = ''
as $$
  select ((extract(year from p_to) - extract(year from p_from)) * 12
    + extract(month from p_to) - extract(month from p_from))::integer;
$$;

-- What an occurrence has set aside at the end of budget month p_month.
create function public.provision_reserve(
  p_amount_cents bigint,
  p_cycle_start date,
  p_cycle_months integer,
  p_month date
)
returns bigint
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
    when p_month < p_cycle_start then 0::bigint
    else p_amount_cents * least(
      public.months_between(p_cycle_start, p_month) + 1, p_cycle_months
    ) / p_cycle_months
  end;
$$;

-- The occurrences of a provision from its start to the end of the year
-- after p_until, with their cycle (budget month keys).
create function public.provision_occurrences(
  p_provision_id uuid,
  p_until date
)
returns table (
  due_on date,
  due_month date,
  cycle_start date,
  cycle_months integer
)
language sql
stable
security invoker
set search_path = ''
as $$
  with provision as (
    select p.id, p.starts_on, s.budget_month_start_day as start_day
    from public.provisions p
    join public.spaces s on s.id = p.space_id
    where p.id = p_provision_id
  ),
  dates as (
    select
      make_date(y, d.due_month, 1) + least(
        d.due_day,
        extract(day from
          make_date(y, d.due_month, 1) + interval '1 month' - interval '1 day'
        )::integer
      ) - 1 as due_on,
      p.starts_on,
      p.start_day
    from provision p
    join public.provision_due_dates d on d.provision_id = p.id
    cross join generate_series(
      extract(year from p.starts_on)::integer,
      greatest(extract(year from p_until)::integer,
        extract(year from p.starts_on)::integer) + 1
    ) as y
  ),
  kept as (
    select x.due_on, public.budget_month_of(x.due_on, x.start_day) as due_month,
      x.starts_on
    from dates x
  ),
  cycles as (
    select k.due_on, k.due_month,
      least(
        greatest(
          k.starts_on,
          coalesce(
            (lag(k.due_month) over (order by k.due_on) + interval '1 month')::date,
            k.starts_on
          )
        ),
        k.due_month
      ) as cycle_start
    from kept k
    where k.due_month >= k.starts_on
  )
  select c.due_on, c.due_month, c.cycle_start,
    public.months_between(c.cycle_start, c.due_month) + 1
  from cycles c
  order by c.due_on;
$$;

-- Every occurrence of the provisions of a space that matters in budget
-- month p_month, with the transaction settling it.
create function public.provision_occurrence_states(
  p_space_id uuid,
  p_month date
)
returns table (
  provision_id uuid,
  amount_cents bigint,
  currency text,
  category_id uuid,
  due_on date,
  due_month date,
  cycle_start date,
  cycle_months integer,
  transaction_id uuid,
  paid_cents bigint,
  paid_month date
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.amount_cents, p.currency, p.category_id,
    o.due_on, o.due_month, o.cycle_start, o.cycle_months,
    m.transaction_id, -t.amount_cents,
    public.budget_month_of(t.booked_at, s.budget_month_start_day)
  from public.provisions p
  join public.spaces s on s.id = p.space_id
  cross join lateral public.provision_occurrences(p.id, p_month) o
  left join public.provision_matches m
    on m.provision_id = p.id and m.due_on = o.due_on and m.kind <> 'rejected'
  left join public.transactions t on t.id = m.transaction_id
  where p.space_id = p_space_id;
$$;

-- What each provision of a space sets aside in budget month p_month.
create function public.provision_shares(p_space_id uuid, p_month date)
returns table (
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
  with month as (select date_trunc('month', p_month::timestamp)::date as key)
  select o.provision_id, o.category_id, coalesce(c.parent_id, c.id),
    o.currency,
    sum(
      public.provision_reserve(
        o.amount_cents, o.cycle_start, o.cycle_months, month.key)
      - public.provision_reserve(
        o.amount_cents, o.cycle_start, o.cycle_months,
        (month.key - interval '1 month')::date)
    )::bigint
  from public.provision_occurrence_states(p_space_id, p_month) o
  cross join month
  left join public.categories c on c.id = o.category_id
  where month.key between o.cycle_start and o.due_month
  group by o.provision_id, o.category_id, coalesce(c.parent_id, c.id),
    o.currency;
$$;


-- The state of every provision of a space in budget month p_month:
-- * share_cents: set aside this month;
-- * reserved_cents: set aside and not spent yet, at the end of the month;
-- * next_*: the first occurrence not settled yet (its due date may have
--   passed by up to one month);
-- * last_*: the latest settled occurrence; last_shortfall_cents is what
--   was missing when it was paid.
create function public.provision_progress(p_space_id uuid, p_month date)
returns table (
  provision_id uuid,
  name text,
  currency text,
  amount_cents bigint,
  category_id uuid,
  match_pattern text,
  match_tolerance_percent integer,
  due_dates date[],
  share_cents bigint,
  reserved_cents bigint,
  next_due_on date,
  next_months_left integer,
  next_reserved_cents bigint,
  last_due_on date,
  last_transaction_id uuid,
  last_paid_cents bigint,
  last_shortfall_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with month as (select date_trunc('month', p_month::timestamp)::date as key),
  states as (
    select o.*, m.key as month_key,
      (o.transaction_id is not null and o.paid_month <= m.key) as settled,
      public.provision_reserve(
        o.amount_cents, o.cycle_start, o.cycle_months,
        least(m.key, o.due_month)
      ) as reserve_now
    from public.provision_occurrence_states(p_space_id, p_month) o
    cross join month m
  ),
  shares as (
    select * from public.provision_shares(p_space_id, p_month)
  ),
  reserved as (
    select s.provision_id, sum(s.reserve_now)::bigint as cents
    from states s
    where not s.settled
      and s.cycle_start <= s.month_key
      and s.month_key <= (s.due_month + interval '1 month')::date
    group by s.provision_id
  ),
  upcoming as (
    select distinct on (s.provision_id) s.provision_id, s.due_on,
      greatest(public.months_between(s.month_key, s.due_month) + 1, 0)
        as months_left,
      s.reserve_now
    from states s
    where not s.settled
      and s.month_key <= (s.due_month + interval '1 month')::date
    order by s.provision_id, s.due_on
  ),
  settled as (
    select distinct on (s.provision_id) s.provision_id, s.due_on,
      s.transaction_id, s.paid_cents,
      greatest(
        s.amount_cents - public.provision_reserve(
          s.amount_cents, s.cycle_start, s.cycle_months, s.paid_month),
        0
      ) as shortfall
    from states s
    where s.settled
    order by s.provision_id, s.due_on desc
  )
  select p.id, p.name, p.currency, p.amount_cents, p.category_id,
    p.match_pattern, p.match_tolerance_percent,
    array(
      select make_date(2000, d.due_month, d.due_day)
      from public.provision_due_dates d
      where d.provision_id = p.id
      order by d.due_month
    ),
    coalesce(sh.share_cents, 0)::bigint,
    coalesce(r.cents, 0)::bigint,
    u.due_on, u.months_left, u.reserve_now,
    l.due_on, l.transaction_id, l.paid_cents, l.shortfall
  from public.provisions p
  left join shares sh on sh.provision_id = p.id
  left join reserved r on r.provision_id = p.id
  left join upcoming u on u.provision_id = p.id
  left join settled l on l.provision_id = p.id
  where p.space_id = p_space_id
  order by p.name, p.id;
$$;

-- ---------------------------------------------------------------------------
-- Linking transactions
-- ---------------------------------------------------------------------------

-- Links each occurrence not settled yet (whose cycle has started) to the
-- best transaction of the space: a debit of a current account whose label
-- contains the pattern, within the tolerance, booked from the start of the
-- cycle to the end of the budget month after the due date, not linked
-- elsewhere and not unlinked from this provision; the closest to the due
-- date, then to the amount.
create function private.match_provisions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  occurrence record;
  chosen uuid;
  start_day integer;
  today_month date;
begin
  select s.budget_month_start_day into start_day
  from public.spaces s where s.id = p_space_id;
  if not found then
    return;
  end if;
  today_month := public.budget_month_of(current_date, start_day);

  for occurrence in
    select p.id as provision_id, p.amount_cents, p.match_pattern,
      p.match_tolerance_percent, o.due_on, o.due_month, o.cycle_start
    from public.provisions p
    cross join lateral public.provision_occurrences(p.id, current_date) o
    where p.space_id = p_space_id
      and p.match_pattern is not null
      and o.cycle_start <= today_month
      and not exists (
        select 1 from public.provision_matches m
        where m.provision_id = p.id
          and m.due_on = o.due_on
          and m.kind <> 'rejected'
      )
    order by o.due_on, p.id
  loop
    select t.id into chosen
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = p_space_id
      and a.kind = 'checking'
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.amount_cents < 0
      and strpos(t.normalized_label, occurrence.match_pattern) > 0
      and abs(-t.amount_cents - occurrence.amount_cents) * 100
        <= occurrence.amount_cents * occurrence.match_tolerance_percent
      and public.budget_month_of(t.booked_at, start_day)
        between occurrence.cycle_start
        and (occurrence.due_month + interval '1 month')::date
      and not exists (
        select 1 from public.provision_matches m
        where m.transaction_id = t.id
          and (m.kind <> 'rejected'
            or m.provision_id = occurrence.provision_id)
      )
    order by abs(t.booked_at - occurrence.due_on),
      abs(-t.amount_cents - occurrence.amount_cents), t.id
    limit 1;

    if found then
      insert into public.provision_matches
        (transaction_id, provision_id, due_on, kind)
      values (chosen, occurrence.provision_id, occurrence.due_on, 'auto');
    end if;
  end loop;
end;
$$;

-- Every sync links the space's provisions after sorting the transactions:
-- the sorting steps keep their name with a suffix, and the name the sync
-- calls runs both.
alter function private.refresh_account_transactions(uuid)
  rename to refresh_account_categories;

create function private.refresh_account_transactions(p_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_account_categories(p_account_id);
  perform private.match_provisions(a.owner_space_id)
  from public.accounts a where a.id = p_account_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Writes
-- ---------------------------------------------------------------------------

-- Checks the fields of a provision of p_space_id.
create function private.check_provision(
  p_space_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_match_tolerance_percent integer
)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_name is null or length(btrim(p_name)) not between 1 and 50 then
    raise exception 'a provision needs a name' using errcode = '22023';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'a provision needs a positive amount'
      using errcode = '22023';
  end if;
  if coalesce(cardinality(p_due_dates), 0) = 0
    or (select count(distinct extract(month from d)) from unnest(p_due_dates) d)
      <> cardinality(p_due_dates)
    or exists (select 1 from unnest(p_due_dates) d where d is null)
  then
    raise exception 'a provision needs due dates in different months'
      using errcode = '22023';
  end if;
  if p_match_tolerance_percent is null
    or p_match_tolerance_percent not between 0 and 100
  then
    raise exception 'the tolerance is a percentage' using errcode = '22023';
  end if;
  if p_category_id is not null
    and (private.check_space_category(p_space_id, p_category_id)).system_kind
      is not null
  then
    raise exception 'a provision needs an expense category'
      using errcode = '22023';
  end if;
end;
$$;

create function public.create_provision(
  p_space_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_match_pattern text default null,
  p_match_tolerance_percent integer default 10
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
  perform private.check_provision(
    p_space_id, p_name, p_amount_cents, p_category_id, p_due_dates,
    p_match_tolerance_percent
  );

  insert into public.provisions (
    space_id, name, amount_cents, currency, category_id, match_pattern,
    match_tolerance_percent, starts_on, created_by
  )
  values (
    p_space_id, btrim(p_name), p_amount_cents,
    private.space_currency(p_space_id), p_category_id,
    nullif(public.normalize_label(p_match_pattern), ''),
    p_match_tolerance_percent, private.current_budget_month(p_space_id),
    (select auth.uid())
  )
  returning id into result;

  insert into public.provision_due_dates (provision_id, due_month, due_day)
  select result, extract(month from d), extract(day from d)
  from unnest(p_due_dates) d;

  perform private.match_provisions(p_space_id);
  return result;
end;
$$;

-- Same fields; automatic links are made again, and links to a due date
-- that no longer exists are dropped.
create function public.update_provision(
  p_provision_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_match_pattern text default null,
  p_match_tolerance_percent integer default 10
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  provision public.provisions;
begin
  select * into provision from public.provisions where id = p_provision_id;
  if not found or not public.is_space_member(provision.space_id) then
    raise exception 'provision not found' using errcode = '42501';
  end if;
  perform private.check_provision(
    provision.space_id, p_name, p_amount_cents, p_category_id, p_due_dates,
    p_match_tolerance_percent
  );

  update public.provisions
  set name = btrim(p_name),
      amount_cents = p_amount_cents,
      category_id = p_category_id,
      match_pattern = nullif(public.normalize_label(p_match_pattern), ''),
      match_tolerance_percent = p_match_tolerance_percent
  where id = p_provision_id;

  delete from public.provision_due_dates where provision_id = p_provision_id;
  insert into public.provision_due_dates (provision_id, due_month, due_day)
  select p_provision_id, extract(month from d), extract(day from d)
  from unnest(p_due_dates) d;

  delete from public.provision_matches m
  where m.provision_id = p_provision_id
    and (
      m.kind = 'auto'
      or (m.kind = 'manual' and not exists (
        select 1
        from public.provision_occurrences(p_provision_id, m.due_on) o
        where o.due_on = m.due_on
      ))
    );

  perform private.match_provisions(provision.space_id);
end;
$$;

create function public.delete_provision(p_provision_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.provisions p
  where p.id = p_provision_id and public.is_space_member(p.space_id);
  if not found then
    raise exception 'provision not found' using errcode = '42501';
  end if;
end;
$$;

-- Links a transaction to the occurrence of a provision of its space whose
-- due date is the closest to it; the occurrence's previous transaction is
-- unlinked.
create function public.link_provision(
  p_transaction_id uuid,
  p_provision_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid := private.visible_transaction_space(p_transaction_id);
  booked date;
  occurrence date;
begin
  if not exists (
    select 1 from public.provisions p
    where p.id = p_provision_id and p.space_id = target_space
  ) then
    raise exception 'provision not found' using errcode = '42501';
  end if;
  select t.booked_at into booked
  from public.transactions t where t.id = p_transaction_id;

  select o.due_on into occurrence
  from public.provision_occurrences(p_provision_id, booked) o
  order by abs(o.due_on - booked), o.due_on
  limit 1;
  if occurrence is null then
    raise exception 'no due date of this provision fits this transaction'
      using errcode = '22023';
  end if;

  delete from public.provision_matches m
  where (m.transaction_id = p_transaction_id
      and (m.kind <> 'rejected' or m.provision_id = p_provision_id))
    or (m.provision_id = p_provision_id
      and m.due_on = occurrence
      and m.kind <> 'rejected');

  insert into public.provision_matches
    (transaction_id, provision_id, due_on, kind)
  values (p_transaction_id, p_provision_id, occurrence, 'manual');
end;
$$;

-- Unlinks a transaction from its provision; it is not linked to it
-- automatically again, and the occurrence looks for another transaction.
create function public.unlink_provision(p_transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid := private.visible_transaction_space(p_transaction_id);
begin
  update public.provision_matches m
  set kind = 'rejected'
  where m.transaction_id = p_transaction_id and m.kind <> 'rejected';
  perform private.match_provisions(target_space);
end;
$$;

-- ---------------------------------------------------------------------------
-- Budget: a linked transaction gives way to the monthly shares
-- ---------------------------------------------------------------------------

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
join public.accounts a on a.id = t.account_id
join public.categories c on c.id = s.category_id
left join public.transactions p on p.id = t.transfer_pair_id
left join public.accounts pa on pa.id = p.account_id
left join public.provision_matches pm
  on pm.transaction_id = t.id and pm.kind <> 'rejected'
where a.kind = 'checking'
  and t.mirror_of is null;

-- Same contract; spending leaves out the transactions linked to a
-- provision and counts the provisions' shares of the month instead.
create or replace function public.month_summary(p_space_id uuid, p_month date)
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
  shares as (
    select x.currency, sum(x.share_cents)::bigint as cents
    from public.provision_shares(p_space_id, p_month) x
    where exists (select 1 from bounds)
    group by x.currency
  ),
  currencies as (
    select a.currency from public.accounts a
    where a.owner_space_id = p_space_id and a.kind = 'checking'
    union
    select f.currency from month_flows f
    union
    select x.currency from shares x
  )
  select
    c.currency,
    coalesce(sum(f.amount_cents) filter (where f.flow = 'income'), 0)::bigint,
    (coalesce(-sum(f.amount_cents)
      filter (where f.flow = 'expense' and f.provision_id is null), 0)
      + coalesce(max(x.cents), 0))::bigint,
    coalesce(-sum(f.amount_cents) filter (where f.flow = 'savings'), 0)::bigint
  from currencies c
  cross join bounds
  left join month_flows f on f.currency = c.currency
  left join shares x on x.currency = c.currency
  group by c.currency
  order by c.currency;
$$;

-- Same contract; a budget's spending leaves out the transactions linked to
-- a provision and counts the shares of the provisions of its category (all
-- of them for the month's total).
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

-- ---------------------------------------------------------------------------
-- Recurring series and the balance header
-- ---------------------------------------------------------------------------

-- The recurring series of a space's current accounts today. A series is
-- expected when it has no transaction yet this budget month and its next
-- date falls in it (or has passed).
create function public.recurring_series(p_space_id uuid)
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
    cross join space sp
    where a.owner_space_id = p_space_id
      and a.kind = 'checking'
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.signature is not null
      and t.amount_cents <> 0
      and t.booked_at >= public.budget_month_start(
        (sp.current_month - interval '3 months')::date, sp.start_day)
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

-- The balance header of a space today, by currency:
-- available = balance - reserved - planned_out;
-- month_end = balance - planned_out + planned_in.
create function public.balance_header(p_space_id uuid)
returns table (
  currency text,
  balance_cents bigint,
  reserved_cents bigint,
  planned_out_cents bigint,
  planned_in_cents bigint,
  available_cents bigint,
  month_end_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select public.budget_month_of(current_date, s.budget_month_start_day)
      as month
    from public.spaces s
    where s.id = p_space_id
  ),
  balances as (
    select a.currency,
      sum(coalesce(a.expected_balance_cents, a.balance_cents))::bigint as cents
    from public.accounts a
    where a.owner_space_id = p_space_id and a.kind = 'checking'
    group by a.currency
  ),
  reserved as (
    select p.currency, sum(p.reserved_cents)::bigint as cents
    from space sp
    cross join lateral public.provision_progress(p_space_id, sp.month) p
    group by p.currency
  ),
  planned as (
    select r.currency,
      coalesce(-sum(r.amount_cents) filter (where r.amount_cents < 0), 0)::bigint
        as out_cents,
      coalesce(sum(r.amount_cents) filter (where r.amount_cents > 0), 0)::bigint
        as in_cents
    from public.recurring_series(p_space_id) r
    where r.expected
    group by r.currency
  ),
  currencies as (
    select b.currency from balances b
    union select r.currency from reserved r
    union select p.currency from planned p
  ),
  totals as (
    select c.currency,
      coalesce(b.cents, 0) as balance,
      coalesce(r.cents, 0) as reserved,
      coalesce(p.out_cents, 0) as planned_out,
      coalesce(p.in_cents, 0) as planned_in
    from currencies c
    left join balances b on b.currency = c.currency
    left join reserved r on r.currency = c.currency
    left join planned p on p.currency = c.currency
    where exists (select 1 from space)
  )
  select t.currency, t.balance, t.reserved, t.planned_out, t.planned_in,
    t.balance - t.reserved - t.planned_out,
    t.balance - t.planned_out + t.planned_in
  from totals t
  order by t.currency;
$$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke all on public.provisions, public.provision_due_dates,
  public.provision_matches
from anon, authenticated;

grant select on public.provisions, public.provision_due_dates,
  public.provision_matches
to authenticated;

grant select on public.provisions, public.provision_due_dates,
  public.provision_matches
to service_role;

revoke execute on function
  private.match_provisions(uuid),
  private.refresh_account_transactions(uuid),
  private.refresh_account_categories(uuid),
  private.check_provision(uuid, text, bigint, uuid, date[], integer)
from public, anon, authenticated;

revoke execute on function
  public.months_between(date, date),
  public.provision_reserve(bigint, date, integer, date),
  public.provision_occurrences(uuid, date),
  public.provision_occurrence_states(uuid, date),
  public.provision_shares(uuid, date),
  public.provision_progress(uuid, date),
  public.create_provision(uuid, text, bigint, uuid, date[], text, integer),
  public.update_provision(uuid, text, bigint, uuid, date[], text, integer),
  public.delete_provision(uuid),
  public.link_provision(uuid, uuid),
  public.unlink_provision(uuid),
  public.recurring_series(uuid),
  public.balance_header(uuid)
from public, anon;

grant execute on function
  public.months_between(date, date),
  public.provision_reserve(bigint, date, integer, date)
to authenticated, service_role;

grant execute on function
  public.provision_occurrences(uuid, date),
  public.provision_occurrence_states(uuid, date),
  public.provision_shares(uuid, date),
  public.provision_progress(uuid, date),
  public.create_provision(uuid, text, bigint, uuid, date[], text, integer),
  public.update_provision(uuid, text, bigint, uuid, date[], text, integer),
  public.delete_provision(uuid),
  public.link_provision(uuid, uuid),
  public.unlink_provision(uuid),
  public.recurring_series(uuid),
  public.balance_header(uuid)
to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.provisions enable row level security;
alter table public.provision_due_dates enable row level security;
alter table public.provision_matches enable row level security;

create policy provisions_select_member on public.provisions
for select to authenticated
using (public.is_space_member(space_id));

create policy provision_due_dates_select_member on public.provision_due_dates
for select to authenticated
using (
  exists (
    select 1 from public.provisions p
    where p.id = provision_id and public.is_space_member(p.space_id)
  )
);

create policy provision_matches_select_member on public.provision_matches
for select to authenticated
using (
  exists (
    select 1 from public.provisions p
    where p.id = provision_id and public.is_space_member(p.space_id)
  )
);
