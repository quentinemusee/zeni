-- Zeni: a payment that comes back is only expected when it looks like one,
-- and a member can tell that it is not.
--
-- `recurring_series` took one transaction of the same signature in each of
-- the last three months for a payment that comes back. Three meals ordered
-- from the same place, a few weeks apart, then showed as a bill to come, and
-- lowered what is available. It now also asks for the rhythm and the amount
-- of a bill: about a month between two of them, and no amount more than half
-- above the smallest. What still passes wrongly, a member dismisses:
-- `ignored_series` keeps it, for the whole space, until someone puts it back.

create table public.ignored_series (
  space_id uuid not null references public.spaces (id) on delete cascade,
  signature text not null check (length(signature) between 1 and 500),
  -- -1 for what is paid, 1 for what is received: a refund that comes back is
  -- not the bill of the same name.
  direction smallint not null check (direction in (-1, 1)),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  created_at timestamptz not null default now(),
  primary key (space_id, signature, direction, currency)
);

alter table public.ignored_series enable row level security;

create policy ignored_series_select on public.ignored_series
for select to authenticated
using (public.is_space_member(space_id));

revoke all on public.ignored_series from public, anon, authenticated;
grant select on public.ignored_series to authenticated;

-- Stops expecting the payments of p_signature in the space, for the side
-- p_amount_cents is on.
create function public.ignore_recurring_series(
  p_space_id uuid,
  p_signature text,
  p_amount_cents bigint,
  p_currency text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents = 0 then
    raise exception 'an amount tells the side' using errcode = '22023';
  end if;
  insert into public.ignored_series (space_id, signature, direction, currency)
  values (p_space_id, p_signature, sign(p_amount_cents), p_currency)
  on conflict do nothing;
end;
$$;

-- Expects them again.
create function public.restore_recurring_series(
  p_space_id uuid,
  p_signature text,
  p_amount_cents bigint,
  p_currency text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  delete from public.ignored_series i
  where i.space_id = p_space_id
    and i.signature = p_signature
    and i.direction = sign(p_amount_cents)
    and i.currency = p_currency;
end;
$$;

revoke execute on function
  public.ignore_recurring_series(uuid, text, bigint, text),
  public.restore_recurring_series(uuid, text, bigint, text)
from public, anon;
grant execute on function
  public.ignore_recurring_series(uuid, text, bigint, text),
  public.restore_recurring_series(uuid, text, bigint, text)
to authenticated;

-- Same contract. A series is three transactions, one in each of the last
-- three months, 24 to 37 days apart (a debit moves with the weekends, a
-- month has 28 to 31 days), whose largest amount is at most one and a half
-- times the smallest; and nobody dismissed it.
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
      and not exists (
        select 1 from public.ignored_series i
        where i.space_id = p_space_id
          and i.signature = r.signature
          and i.direction = r.direction
          and i.currency = r.currency
      )
    group by r.signature, r.direction, r.currency
    having count(*) = 3 and count(distinct r.month) = 3
      and (array_agg(r.booked_at order by r.booked_at))[2] - min(r.booked_at)
        between 24 and 37
      and max(r.booked_at) - (array_agg(r.booked_at order by r.booked_at))[2]
        between 24 and 37
      and 2 * max(abs(r.amount_cents)) <= 3 * min(abs(r.amount_cents))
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
