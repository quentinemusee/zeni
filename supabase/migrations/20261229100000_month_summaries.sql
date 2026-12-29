-- Several months at once (statistics over the months): the figures of
-- `month_summary` for a run of budget months that ends with the one of
-- `p_until`, in one call. Same calculation and same row level security as
-- one month: the app shows them beside the month they come from, so they
-- must agree. At most 36 months.

create function public.month_summaries(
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
  select
    m.month::date,
    s.currency,
    s.income_cents,
    s.spent_cents,
    s.saved_cents
  from generate_series(
    date_trunc('month', p_until::timestamp)
      - make_interval(months => least(greatest(p_months, 1), 36) - 1),
    date_trunc('month', p_until::timestamp),
    interval '1 month'
  ) as m(month)
  cross join lateral public.month_summary(p_space_id, m.month::date) s
  order by m.month, s.currency;
$$;

revoke execute on function public.month_summaries(uuid, date, integer)
from public, anon;

grant execute on function public.month_summaries(uuid, date, integer)
to authenticated;
