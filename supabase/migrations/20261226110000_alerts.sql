-- Milestone 8, alerts: what a bank sync and a daily job write in the inbox.
--
-- * After a successful sync, `evaluate_alerts(connections)` looks at the
--   spaces its transactions count in: thresholds reached by the current
--   budget month, new large expenses, new subscriptions. Each part runs on
--   its own: one that fails is left for the next sync and stops nothing.
--   Evaluating twice tells nothing twice.
-- * Budgets are evaluated once per member, under their row level security, by
--   the very function the app calls: an alert never counts what its reader
--   cannot see (see `budget_progress_as`).
-- * Large expenses are booked expenses that arrived since the connection was
--   last looked at. Pending ones wait: banks rewrite them until they are
--   booked. The first import of an account is history, not news.
-- * A subscription is new when the recurring payments of the space show it for
--   the first time and it started within the three months they look at.
-- * Every day: consents about to expire, and the purge of old notifications.

-- ---------------------------------------------------------------------------
-- Seeing what a member sees
-- ---------------------------------------------------------------------------

-- Makes auth.uid() answer p_user_id, for the few functions that must know
-- what a member sees or act in their name. Returns the claims to put back in
-- `request.jwt.claims` right after; an error puts them back by itself, with
-- the rest of its block.
create function private.act_as(p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := coalesce(current_setting('request.jwt.claims', true), '');
begin
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_user_id, 'role', 'authenticated')::text,
    true
  );
  if (select auth.uid()) is distinct from p_user_id then
    raise exception 'cannot act as this user' using errcode = '42501';
  end if;
  return claims;
end;
$$;

-- Migrations and SECURITY DEFINER functions run as `postgres`, which row
-- level security does not stop. The functions of this role are stopped by it:
-- it has the rights of `authenticated`, nothing more, and nobody signs in
-- with it.
do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_roles where rolname = 'zeni_member_reader'
  ) then
    create role zeni_member_reader nologin inherit;
  end if;
end;
$$;

grant authenticated to zeni_member_reader;
grant zeni_member_reader to postgres with inherit true, set true;

-- `budget_progress` under the row level security of whoever auth.uid() is.
create function private.budget_progress_with_rls(
  p_space_id uuid,
  p_month date
)
returns table (
  budget_id uuid,
  category_id uuid,
  currency text,
  available_cents bigint,
  spent_cents bigint
)
language sql
security definer
set search_path = ''
as $$
  select b.budget_id, b.category_id, b.currency, b.available_cents,
    b.spent_cents
  from public.budget_progress(p_space_id, p_month) b;
$$;

-- An owner needs CREATE on the schema when the function is handed over.
grant create on schema private to zeni_member_reader;
alter function private.budget_progress_with_rls(uuid, date)
  owner to zeni_member_reader;
revoke create on schema private from zeni_member_reader;

-- The budgets of a space in a month, as the app shows them to p_user_id.
create function private.budget_progress_as(
  p_user_id uuid,
  p_space_id uuid,
  p_month date
)
returns table (
  budget_id uuid,
  category_id uuid,
  currency text,
  available_cents bigint,
  spent_cents bigint
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := private.act_as(p_user_id);
begin
  return query select * from private.budget_progress_with_rls(p_space_id, p_month);
  perform set_config('request.jwt.claims', claims, true);
end;
$$;

-- Whether p_user_id sees the details of an account: the rule of the app,
-- asked for someone else.
create function private.can_see_account_as(p_user_id uuid, p_account_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := private.act_as(p_user_id);
  result boolean := public.can_see_account(p_account_id);
begin
  perform set_config('request.jwt.claims', claims, true);
  return result;
end;
$$;

-- The spaces the transactions of a connection count in: those of the
-- accounts it feeds, and those some of their expenses are shared in.
create function private.connection_spaces(p_connection_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  with fed as (
    select a.id, a.owner_space_id
    from public.accounts a
    where private.fed_by(a.id, p_connection_id)
  )
  select f.owner_space_id from fed f
  union
  select e.space_id
  from public.shared_expenses e
  join public.transactions t on t.id = e.transaction_id
  join fed f on f.id = t.account_id;
$$;

-- ---------------------------------------------------------------------------
-- Budgets
-- ---------------------------------------------------------------------------

-- The thresholds a user was told about, or passed at the same time as a
-- higher one: one alert per user, budget, month and threshold, ever.
create table private.alert_events (
  user_id uuid not null references auth.users (id) on delete cascade,
  budget_id uuid not null references public.budgets (id) on delete cascade,
  month date not null,
  percent integer not null,
  created_at timestamptz not null default now(),
  primary key (user_id, budget_id, month, percent)
);

create index alert_events_budget_id_idx on private.alert_events (budget_id);

-- Tells each member of a space the thresholds their current month reached:
-- the highest of a budget, unless a higher one was told before. With nothing
-- available, the first cent spent reaches them all.
create function private.notify_budgets(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_month date := private.current_budget_month(p_space_id);
begin
  with progress as (
    select m.user_id, b.*,
      coalesce(
        (select t.percents from public.alert_thresholds t
         where t.user_id = m.user_id and t.budget_id = b.budget_id),
        (select t.percents from public.alert_thresholds t
         where t.user_id = m.user_id and t.budget_id is null)
      ) as percents
    from public.space_members m
    join public.notification_settings s
      on s.user_id = m.user_id and s.budget_alerts
    cross join lateral private.budget_progress_as(
      m.user_id, p_space_id, current_month) b
    where m.space_id = p_space_id
      and not exists (
        select 1 from public.space_alert_mutes x
        where x.user_id = m.user_id and x.space_id = m.space_id
      )
  ),
  recorded as (
    insert into private.alert_events (user_id, budget_id, month, percent)
    select p.user_id, p.budget_id, current_month, percent
    from progress p
    cross join lateral unnest(p.percents) percent
    where p.spent_cents > 0
      and p.spent_cents * 100 >= percent * p.available_cents
    on conflict do nothing
    returning user_id, budget_id, percent
  ),
  reached as (
    select r.user_id, r.budget_id, max(r.percent) as percent
    from recorded r
    group by r.user_id, r.budget_id
  )
  insert into public.notifications (user_id, space_id, kind, payload)
  select p.user_id, p_space_id, 'budget_threshold',
    jsonb_build_object(
      'budget_id', p.budget_id,
      'category_id', p.category_id,
      'percent', r.percent,
      'spent_cents', p.spent_cents,
      'budgeted_cents', p.available_cents,
      'currency', p.currency,
      'month', current_month
    )
  from reached r
  join progress p on p.user_id = r.user_id and p.budget_id = r.budget_id
  where not exists (
    select 1 from private.alert_events e
    where e.user_id = r.user_id
      and e.budget_id = r.budget_id
      and e.month = current_month
      and e.percent > r.percent
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Large expenses
-- ---------------------------------------------------------------------------

-- Up to when the transactions a connection brought were looked at.
create table private.alert_marks (
  connection_id uuid primary key references public.bank_connections (id)
    on delete cascade,
  seen_until timestamptz not null
);

-- What the banks linked before this migration brought is known.
insert into private.alert_marks (connection_id, seen_until)
select c.id, c.last_synced_at
from public.bank_connections c
where c.last_synced_at is not null;

-- Tells the expenses a connection brought since it was last looked at to who
-- sees their account and set a limit they reach. An expense is what budgets
-- count as one: no internal transfer, no savings, no card transaction the
-- current account repeats. Only the last days count: an old transaction may
-- arrive late.
create function private.notify_large_expenses(p_connection_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  synced_at timestamptz;
  mark timestamptz;
begin
  select c.last_synced_at into synced_at
  from public.bank_connections c where c.id = p_connection_id;
  if synced_at is null then
    return;
  end if;
  select m.seen_until into mark
  from private.alert_marks m where m.connection_id = p_connection_id;

  -- A card purchase told before the current account showed it: its
  -- notification now speaks of the transaction the app keeps.
  update public.notifications n
  set payload = n.payload || jsonb_build_object(
    'transaction_id', kept.id, 'account_id', kept.account_id)
  from public.transactions card
  join public.transactions kept on kept.id = card.mirror_of
  where n.transaction_id = card.id
    and n.kind = 'large_expense'
    and not exists (
      select 1 from public.notifications o
      where o.transaction_id = kept.id
        and o.user_id = n.user_id
        and o.kind = n.kind
    );

  insert into public.notifications (user_id, space_id, kind, payload)
  select distinct on (t.id, m.user_id) m.user_id, m.space_id, 'large_expense',
    jsonb_build_object(
      'transaction_id', t.id,
      'account_id', t.account_id,
      'label', coalesce(nullif(btrim(t.counterparty), ''), btrim(t.raw_label)),
      'amount_cents', t.amount_cents,
      'currency', t.currency,
      'booked_on', t.booked_at
    )
  from public.accounts a
  join public.transactions t on t.account_id = a.id
  left join public.account_visibilities v on v.account_id = a.id
  join public.space_members m on m.space_id in (a.owner_space_id, v.space_id)
  join public.notification_settings s
    on s.user_id = m.user_id and -t.amount_cents >= s.large_expense_cents
  where private.fed_by(a.id, p_connection_id)
    and a.created_at <= mark
    and t.created_at > mark
    and t.booked_at >= mark::date - 10
    and t.status = 'booked'
    and exists (
      select 1 from public.v_budget_flows f
      where f.transaction_id = t.id and f.flow = 'expense'
    )
    and private.can_see_account_as(m.user_id, a.id)
  -- Through the account's own space, else the one that shows the most of it.
  order by t.id, m.user_id, m.space_id = a.owner_space_id desc,
    v.level desc, m.space_id
  on conflict do nothing;

  insert into private.alert_marks (connection_id, seen_until)
  values (p_connection_id, synced_at)
  on conflict (connection_id) do update set seen_until = excluded.seen_until;
end;
$$;

-- ---------------------------------------------------------------------------
-- New subscriptions
-- ---------------------------------------------------------------------------

-- The recurring expenses already seen in each space, with one of their
-- payments: signatures change when the words of a bank are learnt, payments
-- do not.
create table private.known_series (
  space_id uuid not null references public.spaces (id) on delete cascade,
  signature text not null,
  currency text not null,
  transaction_id uuid not null references public.transactions (id)
    on delete cascade,
  known_since timestamptz not null default now(),
  primary key (space_id, signature, currency)
);

create index known_series_transaction_id_idx
  on private.known_series (transaction_id);

-- The accounts whose series were recorded once: those of an account seen for
-- the first time are old ones, all at the same time.
create table private.series_baselines (
  space_id uuid not null references public.spaces (id) on delete cascade,
  account_id uuid not null references public.accounts (id) on delete cascade,
  primary key (space_id, account_id)
);

create index series_baselines_account_id_idx
  on private.series_baselines (account_id);

-- Tells the members of a space the recurring expenses that appeared. Every
-- member sees the accounts of the space, so its series are the same for all.
create function private.notify_subscriptions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  window_start date;
begin
  select public.budget_month_start(
    (private.current_budget_month(s.id) - interval '3 months')::date,
    s.budget_month_start_day
  ) into window_start
  from public.spaces s where s.id = p_space_id;

  with series as (
    select r.signature, r.currency, r.account_id, p.*
    from public.recurring_series(p_space_id) r
    cross join lateral (
      select min(t.booked_at) as first_booked_on,
        (array_agg(t.account_id order by t.booked_at, t.id))[1]
          as first_account_id,
        (array_agg(t.id order by t.booked_at desc, t.id desc))[1]
          as latest_id
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where a.owner_space_id = p_space_id
        and t.signature = r.signature
        and t.currency = r.currency
        and t.amount_cents < 0
        and t.status = 'booked'
        and t.mirror_of is null
    ) p
    where r.amount_cents < 0 and p.latest_id is not null
  ),
  recorded as (
    insert into private.known_series (
      space_id, signature, currency, transaction_id
    )
    select p_space_id, s.signature, s.currency, s.latest_id
    from series s
    on conflict do nothing
    returning signature, currency
  ),
  started as (
    select s.latest_id
    from series s
    join recorded r on r.signature = s.signature and r.currency = s.currency
    where s.first_booked_on >= window_start
      and exists (
        select 1 from private.series_baselines b
        where b.space_id = p_space_id and b.account_id = s.account_id
      )
      -- Known under another signature, or in the space the account left.
      and not exists (
        select 1
        from private.known_series k
        join public.transactions t on t.id = k.transaction_id
        where t.signature = s.signature and t.currency = s.currency
      )
      -- A month of history before the first payment, or earlier ones may
      -- simply be out of reach.
      and exists (
        select 1 from public.transactions t
        where t.account_id = s.first_account_id
          and t.booked_at <= s.first_booked_on - 35
      )
  )
  insert into public.notifications (user_id, space_id, kind, payload)
  select m.user_id, p_space_id, 'new_subscription',
    jsonb_build_object(
      'transaction_id', t.id,
      'label', coalesce(nullif(btrim(t.counterparty), ''), btrim(t.raw_label)),
      'amount_cents', t.amount_cents,
      'currency', t.currency
    )
  from started s
  join public.transactions t on t.id = s.latest_id
  join public.space_members m on m.space_id = p_space_id
  join public.notification_settings o
    on o.user_id = m.user_id and o.new_subscriptions
  on conflict do nothing;

  -- An account without any transaction still waits for its first import.
  insert into private.series_baselines (space_id, account_id)
  select a.owner_space_id, a.id
  from public.accounts a
  where a.owner_space_id = p_space_id
    and exists (select 1 from public.transactions t where t.account_id = a.id)
  on conflict do nothing;
end;
$$;

-- ---------------------------------------------------------------------------
-- After a sync (service_role RPC)
-- ---------------------------------------------------------------------------

-- Writes the notifications the successful syncs of p_connection_ids give rise
-- to; each space is looked at once. Warnings hold no more than an error code:
-- database logs are not a place for what users spend.
--
-- Budgets are computed for each member, over all their months: this may
-- outlast the 8 seconds the API gives a statement. Nobody waits for it, and
-- PostgREST applies the timeout set here.
create function public.evaluate_alerts(p_connection_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  target uuid;
begin
  foreach target in array p_connection_ids loop
    begin
      perform private.notify_large_expenses(target);
    exception when others then
      raise warning 'large expenses not evaluated: %', sqlstate;
    end;
  end loop;

  for target in
    select distinct s
    from unnest(p_connection_ids) c
    cross join lateral private.connection_spaces(c) s
    order by s
  loop
    begin
      perform private.notify_budgets(target);
    exception when others then
      raise warning 'budget alerts not evaluated: %', sqlstate;
    end;
    begin
      perform private.notify_subscriptions(target);
    exception when others then
      raise warning 'subscriptions not evaluated: %', sqlstate;
    end;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Expiring consents
-- ---------------------------------------------------------------------------

-- Reminds the owners of the active connections whose consent expires within
-- seven days, once a day. days_left counts like the app: whole hours, in days
-- rounded up. A reminder replaces the unread ones before it.
create function private.remind_consents()
returns void
language sql
security definer
set search_path = ''
as $$
  with reminded as (
    insert into public.notifications (user_id, kind, payload)
    select c.owner_id, 'consent_expiring',
      jsonb_build_object(
        'connection_id', c.id,
        'institution_name', c.institution_name,
        'expires_at', c.consent_expires_at,
        'days_left', ceil(
          trunc(extract(epoch from c.consent_expires_at - now()) / 3600) / 24
        )::integer
      )
    from public.bank_connections c
    join public.notification_settings s
      on s.user_id = c.owner_id and s.consent_reminders
    where c.status = 'active'
      and c.consent_expires_at > now()
      and c.consent_expires_at <= now() + interval '7 days'
    on conflict do nothing
    returning connection_id
  )
  delete from public.notifications n
  using reminded r
  where n.connection_id = r.connection_id and n.read_at is null;
$$;

-- A renewed or closed consent has nothing left to remind.
create function private.forget_consent_reminders()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.notifications
  where connection_id = new.id and read_at is null;
  return null;
end;
$$;

create trigger bank_connections_forget_reminders
after update of consent_expires_at, status on public.bank_connections
for each row
when (
  old.consent_expires_at is distinct from new.consent_expires_at
  or new.status <> 'active'
)
execute function private.forget_consent_reminders();

-- ---------------------------------------------------------------------------
-- Every day
-- ---------------------------------------------------------------------------

-- Reminders, then the purge of the notifications older than 90 days, then
-- the pushes. A part that fails does not stop the next.
create function private.run_daily_notifications()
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
    delete from public.notifications
    where created_at < now() - interval '90 days';
  exception when others then
    raise warning 'old notifications not purged: %', sqlstate;
  end;
  perform private.request_push();
end;
$$;

-- 07:00 UTC: 8 or 9 in the morning in Paris. The alerts of the scheduled syncs,
-- three hours earlier, wait for this push: nobody is woken up by their budget.
select cron.schedule(
  'notify-daily',
  '0 7 * * *',
  'select private.run_daily_notifications()'
);

-- ---------------------------------------------------------------------------
-- Privileges and RLS
-- ---------------------------------------------------------------------------

-- Internal tables: RLS without any policy, nobody but the functions above.
alter table private.alert_events enable row level security;
alter table private.alert_marks enable row level security;
alter table private.known_series enable row level security;
alter table private.series_baselines enable row level security;

revoke all on private.alert_events, private.alert_marks, private.known_series,
  private.series_baselines
from public, anon, authenticated;

revoke execute on function
  private.act_as(uuid),
  private.budget_progress_with_rls(uuid, date),
  private.budget_progress_as(uuid, uuid, date),
  private.can_see_account_as(uuid, uuid),
  private.connection_spaces(uuid),
  private.notify_budgets(uuid),
  private.notify_large_expenses(uuid),
  private.notify_subscriptions(uuid),
  private.remind_consents(),
  private.forget_consent_reminders(),
  private.run_daily_notifications()
from public, anon, authenticated;

revoke execute on function public.evaluate_alerts(uuid[])
from public, anon, authenticated;
grant execute on function public.evaluate_alerts(uuid[]) to service_role;
