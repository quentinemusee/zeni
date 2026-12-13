-- Provisions follow a merchant signature instead of a label fragment and an
-- amount tolerance.
--
-- * A provision is created from a past transaction (or from nothing): it
--   takes that transaction's signature, and every later transaction with
--   the same signature in the space links to the closest occurrence,
--   whatever its amount.
-- * Created from a past transaction, the provision starts in the budget
--   month of that transaction, which pays the occurrence it falls on; the
--   following occurrences link by signature.

alter table public.provisions
  add column signature text
    check (signature is null or length(signature) between 1 and 200);

drop function public.provision_progress(uuid, date);
drop function public.create_provision(
  uuid, text, bigint, uuid, date[], text, integer);
drop function public.update_provision(
  uuid, text, bigint, uuid, date[], text, integer);
drop function private.check_provision(
  uuid, text, bigint, uuid, date[], integer);

alter table public.provisions
  drop column match_pattern,
  drop column match_tolerance_percent;

-- Same as before, with the signature instead of the pattern and tolerance.
create function public.provision_progress(p_space_id uuid, p_month date)
returns table (
  provision_id uuid,
  name text,
  currency text,
  amount_cents bigint,
  category_id uuid,
  signature text,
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
    p.signature,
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

-- Links each occurrence not settled yet (whose cycle has started) to the
-- debit of a current account of the space with the provision's signature,
-- booked from the start of the cycle to the end of the budget month after
-- the due date, not linked elsewhere and not unlinked from this provision;
-- the closest to the due date, then to the amount.
create or replace function private.match_provisions(p_space_id uuid)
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
    select p.id as provision_id, p.amount_cents, p.signature,
      o.due_on, o.due_month, o.cycle_start
    from public.provisions p
    cross join lateral public.provision_occurrences(p.id, current_date) o
    where p.space_id = p_space_id
      and p.signature is not null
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
      and t.signature = occurrence.signature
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

-- Checks the fields of a provision of p_space_id.
create function private.check_provision(
  p_space_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[]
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
  if p_category_id is not null
    and (private.check_space_category(p_space_id, p_category_id)).system_kind
      is not null
  then
    raise exception 'a provision needs an expense category'
      using errcode = '22023';
  end if;
end;
$$;

-- The signature and booking day of a transaction of p_space_id the caller
-- can see; raises otherwise.
create function private.provision_source(
  p_space_id uuid,
  p_transaction_id uuid
)
returns public.transactions
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.transactions;
begin
  if private.visible_transaction_space(p_transaction_id) <> p_space_id then
    raise exception 'transaction not found' using errcode = '42501';
  end if;
  select * into result from public.transactions where id = p_transaction_id;
  return result;
end;
$$;

-- Creates a provision; from p_source_transaction_id when given, whose
-- signature it follows and which pays the occurrence it falls on.
create function public.create_provision(
  p_space_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_source_transaction_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  result uuid;
  source public.transactions;
  start_month date;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  perform private.check_provision(
    p_space_id, p_name, p_amount_cents, p_category_id, p_due_dates
  );
  start_month := private.current_budget_month(p_space_id);
  if p_source_transaction_id is not null then
    source := private.provision_source(p_space_id, p_source_transaction_id);
    start_month := least(
      start_month,
      public.budget_month_of(
        source.booked_at,
        (select s.budget_month_start_day from public.spaces s
         where s.id = p_space_id)
      )
    );
  end if;

  insert into public.provisions (
    space_id, name, amount_cents, currency, category_id, signature,
    starts_on, created_by
  )
  values (
    p_space_id, btrim(p_name), p_amount_cents,
    private.space_currency(p_space_id), p_category_id, source.signature,
    start_month, (select auth.uid())
  )
  returning id into result;

  insert into public.provision_due_dates (provision_id, due_month, due_day)
  select result, extract(month from d), extract(day from d)
  from unnest(p_due_dates) d;

  if p_source_transaction_id is not null then
    perform public.link_provision(p_source_transaction_id, result);
  end if;
  perform private.match_provisions(p_space_id);
  return result;
end;
$$;

-- Same fields; a new source transaction gives its signature. Automatic
-- links are made again, and links to a due date that no longer exists are
-- dropped.
create function public.update_provision(
  p_provision_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_source_transaction_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  provision public.provisions;
  source public.transactions;
begin
  select * into provision from public.provisions where id = p_provision_id;
  if not found or not public.is_space_member(provision.space_id) then
    raise exception 'provision not found' using errcode = '42501';
  end if;
  perform private.check_provision(
    provision.space_id, p_name, p_amount_cents, p_category_id, p_due_dates
  );
  if p_source_transaction_id is not null then
    source := private.provision_source(
      provision.space_id, p_source_transaction_id);
  end if;

  update public.provisions
  set name = btrim(p_name),
      amount_cents = p_amount_cents,
      category_id = p_category_id,
      signature = case when p_source_transaction_id is null
        then signature else source.signature end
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

  if p_source_transaction_id is not null then
    perform public.link_provision(p_source_transaction_id, p_provision_id);
  end if;
  perform private.match_provisions(provision.space_id);
end;
$$;

revoke execute on function
  private.check_provision(uuid, text, bigint, uuid, date[]),
  private.provision_source(uuid, uuid)
from public, anon, authenticated;

revoke execute on function
  public.provision_progress(uuid, date),
  public.create_provision(uuid, text, bigint, uuid, date[], uuid),
  public.update_provision(uuid, text, bigint, uuid, date[], uuid)
from public, anon;

grant execute on function
  public.provision_progress(uuid, date),
  public.create_provision(uuid, text, bigint, uuid, date[], uuid),
  public.update_provision(uuid, text, bigint, uuid, date[], uuid)
to authenticated;
