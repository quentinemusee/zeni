-- V1.1, monthly summary: the first morning of a budget month, everyone is told
-- that the one before is over, in each of their spaces.
--
-- The app tells how it went, from what it already has. The payload only holds
-- what a push says: the figures of `month_summary`, as the member sees them.
--
--   month_ended : month (the key of the budget month that ended), currency,
--                 income_cents, spent_cents

alter table public.notification_settings
  add column monthly_summaries boolean not null default true;
grant update (monthly_summaries)
on public.notification_settings to authenticated;

-- A month ends once for each member of each space.
create unique index notifications_once_per_month_end
  on public.notifications (user_id, space_id, (payload ->> 'month'))
  where kind = 'month_ended';

-- `month_summary` under the row level security of whoever auth.uid() is (see
-- `budget_progress_with_rls`).
create function private.month_summary_with_rls(p_space_id uuid, p_month date)
returns table (currency text, income_cents bigint, spent_cents bigint)
language sql
security definer
set search_path = ''
as $$
  select s.currency, s.income_cents, s.spent_cents
  from public.month_summary(p_space_id, p_month) s;
$$;

grant create on schema private to zeni_member_reader;
alter function private.month_summary_with_rls(uuid, date)
  owner to zeni_member_reader;
revoke create on schema private from zeni_member_reader;

-- What came in and went out in a month, as the app shows it to p_user_id.
create function private.month_summary_as(
  p_user_id uuid,
  p_space_id uuid,
  p_month date
)
returns table (currency text, income_cents bigint, spent_cents bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := private.act_as(p_user_id);
begin
  return query select * from private.month_summary_with_rls(p_space_id, p_month);
  perform set_config('request.jwt.claims', claims, true);
end;
$$;

-- Tells the months that ended this morning, or one of the two before: a run
-- may be missed. A month without any money says nothing.
create function private.tell_month_ends(p_today date)
returns void
language sql
security definer
set search_path = ''
as $$
  with ended as (
    select s.id as space_id, private.space_currency(s.id) as currency,
      (now_on.month - interval '1 month')::date as month
    from public.spaces s
    cross join lateral (
      select public.budget_month_of(p_today, s.budget_month_start_day) as month
    ) now_on
    where p_today - public.budget_month_start(
      now_on.month, s.budget_month_start_day) <= 2
  )
  insert into public.notifications (user_id, space_id, kind, payload)
  select m.user_id, e.space_id, 'month_ended',
    jsonb_build_object(
      'month', e.month,
      'currency', x.currency,
      'income_cents', x.income_cents,
      'spent_cents', x.spent_cents
    )
  from ended e
  join public.space_members m on m.space_id = e.space_id
  join public.notification_settings o
    on o.user_id = m.user_id and o.monthly_summaries
  cross join lateral private.month_summary_as(
    m.user_id, e.space_id, e.month) x
  where x.currency = e.currency
    and (x.income_cents > 0 or x.spent_cents > 0)
  on conflict do nothing;
$$;

-- Same contract, with the end of the months.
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
    perform private.tell_month_ends(current_date);
  exception when others then
    raise warning 'monthly summaries not written: %', sqlstate;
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

revoke execute on function
  private.month_summary_with_rls(uuid, date),
  private.month_summary_as(uuid, uuid, date),
  private.tell_month_ends(date)
from public, anon, authenticated;
