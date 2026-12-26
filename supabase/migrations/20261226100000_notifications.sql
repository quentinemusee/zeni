-- Milestone 8, notifications: what each user wants to be told, their inbox
-- and their phones.
--
-- * `notifications` is the in-app inbox and the outbox of the pushes. A row
--   is written once, by the functions of the next migrations; the app shows
--   it, and the Edge Function `notify` claims it once to push it. Payloads
--   hold ids and integer cents, never a formatted text: the app and the push
--   word them in the language of the reader.
-- * A setting that is off means no notification at all, inbox included.
-- * Alert thresholds are percentages of a budget, per user: a template,
--   followed live by every budget that has no thresholds of its own.
-- * Phones register their FCM token. Clients never read tokens back.
--
-- The kinds and their payloads:
--   budget_threshold : budget_id, category_id (null: the whole month),
--                      percent (the threshold), spent_cents, budgeted_cents
--                      (the amount and what rollover carried), currency,
--                      month (the first day of the budget month's key)
--   consent_expiring : connection_id, institution_name, expires_at, days_left
--   change_request   : request_id, request_kind, author_name
--   change_applied   : request_id, request_kind, author_name
--   large_expense    : transaction_id, account_id, label, amount_cents
--                      (negative, as in transactions), currency, booked_on
--   new_subscription : transaction_id (its latest payment), label,
--                      amount_cents (negative), currency

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

create table public.notification_settings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  -- No amount in the pushed texts.
  discreet boolean not null default false,
  budget_alerts boolean not null default true,
  consent_reminders boolean not null default true,
  change_requests boolean not null default true,
  applied_changes boolean not null default true,
  new_subscriptions boolean not null default true,
  -- Expenses from this amount on are notified; null: off.
  large_expense_cents bigint check (large_expense_cents > 0),
  updated_at timestamptz not null default now()
);

create trigger notification_settings_set_updated_at
before update on public.notification_settings
for each row execute function public.set_updated_at();

-- The thresholds of a budget for a user, or their template when budget_id is
-- null. An empty array means no alert.
create table public.alert_thresholds (
  user_id uuid not null references auth.users (id) on delete cascade,
  budget_id uuid references public.budgets (id) on delete cascade,
  percents integer[] not null,
  constraint alert_thresholds_one_per_budget
    unique nulls not distinct (user_id, budget_id),
  constraint alert_thresholds_percents check (
    cardinality(percents) <= 10
    and array_position(percents, null) is null
    and 1 <= all (percents)
    and 999 >= all (percents)
  )
);

create index alert_thresholds_budget_id_idx
  on public.alert_thresholds (budget_id);

-- The members who do not want the budget alerts of a space. Leaving the
-- space forgets it.
create table public.space_alert_mutes (
  user_id uuid not null,
  space_id uuid not null,
  primary key (user_id, space_id),
  foreign key (space_id, user_id)
    references public.space_members (space_id, user_id) on delete cascade
);

create index space_alert_mutes_member_idx
  on public.space_alert_mutes (space_id, user_id);

-- Settings and template come with the profile.
create function private.create_notification_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notification_settings (user_id) values (new.id);
  insert into public.alert_thresholds (user_id, percents)
  values (new.id, '{80,100}');
  return null;
end;
$$;

create trigger profiles_create_notification_defaults
after insert on public.profiles
for each row execute function private.create_notification_defaults();

insert into public.notification_settings (user_id)
select p.id from public.profiles p;

insert into public.alert_thresholds (user_id, percents)
select p.id, '{80,100}' from public.profiles p;

-- Sets the thresholds of a budget the caller sees, or their template when
-- p_budget_id is null: at most ten percentages from 1 to 999, sorted and
-- without duplicates. An empty array turns the alerts off.
create function public.set_alert_thresholds(
  p_budget_id uuid,
  p_percents integer[]
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cleaned integer[];
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_budget_id is not null and not exists (
    select 1 from public.budgets b
    where b.id = p_budget_id and public.is_space_member(b.space_id)
  ) then
    raise exception 'budget not found' using errcode = '42501';
  end if;

  select coalesce(array_agg(distinct p order by p), '{}') into cleaned
  from unnest(p_percents) p;
  if p_percents is null
    or cardinality(cleaned) > 10
    or exists (
      select 1 from unnest(cleaned) p where p is null or p not between 1 and 999
    )
  then
    raise exception 'thresholds are at most ten percentages from 1 to 999'
      using errcode = '22023';
  end if;

  insert into public.alert_thresholds (user_id, budget_id, percents)
  values ((select auth.uid()), p_budget_id, cleaned)
  on conflict on constraint alert_thresholds_one_per_budget
  do update set percents = excluded.percents;
end;
$$;

-- Makes a budget follow the caller's template again.
create function public.reset_alert_thresholds(p_budget_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_budget_id is null then
    raise exception 'the template follows nothing' using errcode = '22023';
  end if;
  delete from public.alert_thresholds
  where user_id = (select auth.uid()) and budget_id = p_budget_id;
end;
$$;

-- Turns the budget alerts of a space the caller belongs to on or off, for
-- them alone.
create function public.set_space_alerts(p_space_id uuid, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if p_enabled is null then
    raise exception 'alerts are on or off' using errcode = '22023';
  end if;
  if p_enabled then
    delete from public.space_alert_mutes
    where user_id = (select auth.uid()) and space_id = p_space_id;
  else
    insert into public.space_alert_mutes (user_id, space_id)
    values ((select auth.uid()), p_space_id)
    on conflict do nothing;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Inbox
-- ---------------------------------------------------------------------------

create type public.notification_kind as enum (
  'budget_threshold',
  'consent_expiring',
  'change_request',
  'change_applied',
  'large_expense',
  'new_subscription'
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  space_id uuid references public.spaces (id) on delete cascade,
  kind public.notification_kind not null,
  payload jsonb not null check (jsonb_typeof(payload) = 'object'),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  -- Not granted to clients, from here on.
  -- When a push claimed it.
  pushed_at timestamptz,
  -- What the payload is about, as real references: a notification goes with
  -- its budget, transaction, request or connection, and each of them is
  -- notified once (see the unique indexes).
  budget_id uuid generated always as ((payload ->> 'budget_id')::uuid) stored
    references public.budgets (id) on delete cascade,
  transaction_id uuid
    generated always as ((payload ->> 'transaction_id')::uuid) stored
    references public.transactions (id) on delete cascade,
  request_id uuid generated always as ((payload ->> 'request_id')::uuid) stored
    references public.space_requests (id) on delete cascade,
  connection_id uuid
    generated always as ((payload ->> 'connection_id')::uuid) stored
    references public.bank_connections (id) on delete cascade
);

create index notifications_user_id_idx
  on public.notifications (user_id, created_at desc);
create index notifications_space_id_idx on public.notifications (space_id);
create index notifications_budget_id_idx on public.notifications (budget_id);
create index notifications_to_push_idx
  on public.notifications (created_at) where pushed_at is null;

-- A transaction or a request is notified once per user and kind, an expiring
-- consent once a day. Writers rely on it with `on conflict do nothing`.
create unique index notifications_once_per_transaction
  on public.notifications (transaction_id, user_id, kind);
create unique index notifications_once_per_request
  on public.notifications (request_id, user_id, kind);
create unique index notifications_once_per_connection_and_day
  on public.notifications
  (connection_id, ((created_at at time zone 'UTC')::date));

-- Marks as read every unread notification of the caller created at or before
-- p_until: what they had on screen, not what arrived since.
create function public.mark_notifications_read(p_until timestamptz)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.notifications
  set read_at = now()
  where user_id = (select auth.uid())
    and read_at is null
    and created_at <= p_until;
$$;

-- Who leaves a space loses what it told them and the thresholds they gave
-- its budgets.
create function private.forget_space_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.notifications
  where user_id = old.user_id and space_id = old.space_id;
  delete from public.alert_thresholds t
  using public.budgets b
  where t.user_id = old.user_id
    and b.id = t.budget_id
    and b.space_id = old.space_id;
  return null;
end;
$$;

create trigger space_members_forget_notifications
after delete on public.space_members
for each row execute function private.forget_space_notifications();

-- ---------------------------------------------------------------------------
-- Devices
-- ---------------------------------------------------------------------------

-- One row per install of the app that receives pushes.
create table private.devices (
  -- The FCM registration token, or the Firebase installation id replacing it.
  token text primary key check (length(token) between 1 and 1024),
  user_id uuid not null references auth.users (id) on delete cascade,
  -- The language of the app on this phone.
  locale text not null check (locale in ('fr', 'en')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index devices_user_id_idx on private.devices (user_id);

-- Sends the caller's pushes to this phone. A phone belongs to the last user
-- who signed in on it: a token of someone else moves to the caller.
create function public.register_device(p_token text, p_locale text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_token is null or length(p_token) not between 1 and 1024
    or p_locale is null or p_locale not in ('fr', 'en')
  then
    raise exception 'a device needs a token and a language, fr or en'
      using errcode = '22023';
  end if;
  insert into private.devices (token, user_id, locale)
  values (p_token, (select auth.uid()), p_locale)
  on conflict (token) do update
  set user_id = excluded.user_id, locale = excluded.locale, updated_at = now();
end;
$$;

-- Stops the caller's pushes to this phone; nothing happens when it is
-- unknown or belongs to someone else.
create function public.unregister_device(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.devices
  where token = p_token and user_id = (select auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- Pushing (service_role RPCs, called by the Edge Functions)
-- ---------------------------------------------------------------------------

-- Takes up to p_limit unread notifications of the last 24 hours that were
-- never pushed, oldest first, with what their texts name and the phones to
-- send them to. A notification is taken once, whatever happens to the push:
-- two runs at the same time share them, neither sends one twice.
create function public.claim_notifications(p_limit integer default 100)
returns table (
  id uuid,
  kind public.notification_kind,
  space_id uuid,
  payload jsonb,
  -- Null in a personal space.
  space_name text,
  -- The budget's category: a translation key, or the name a user gave it.
  category_key text,
  category_name text,
  discreet boolean,
  -- [{token, locale}]
  devices jsonb
)
language sql
security definer
set search_path = ''
as $$
  with picked as (
    select n.id
    from public.notifications n
    where n.pushed_at is null
      and n.read_at is null
      and n.created_at > now() - interval '24 hours'
    order by n.created_at, n.id
    limit p_limit
    for update skip locked
  ),
  claimed as (
    update public.notifications n
    set pushed_at = now()
    from picked
    where n.id = picked.id
    returning n.*
  )
  select c.id, c.kind, c.space_id, c.payload, s.name, k.name_key, k.name,
    coalesce(o.discreet, false),
    coalesce((
      select jsonb_agg(
        jsonb_build_object('token', d.token, 'locale', d.locale)
        order by d.created_at, d.token
      )
      from private.devices d
      where d.user_id = c.user_id
    ), '[]')
  from claimed c
  left join public.notification_settings o on o.user_id = c.user_id
  left join public.spaces s on s.id = c.space_id
  left join public.categories k on k.id = (c.payload ->> 'category_id')::uuid
  order by c.created_at, c.id;
$$;

-- Forgets the phones FCM no longer knows.
create function public.delete_devices(p_tokens text[])
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.devices where token = any (p_tokens);
$$;

-- Asks the Edge Function `notify` to push now, once the transaction commits.
-- Same Vault secrets as the daily sync; without them nothing is sent. Never
-- fails: it runs inside the changes members make.
create function private.request_push()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_url text;
  cron_secret text;
begin
  select decrypted_secret into project_url
  from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into cron_secret
  from vault.decrypted_secrets where name = 'bank_sync_cron_secret';
  if project_url is null or cron_secret is null then
    raise notice 'push skipped: Vault secrets are missing';
    return;
  end if;
  perform net.http_post(
    url := project_url || '/functions/v1/notify',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', cron_secret
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
exception when others then
  raise warning 'push not requested: %', sqlstate;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges, RLS and realtime
-- ---------------------------------------------------------------------------

alter table public.notification_settings enable row level security;
alter table public.alert_thresholds enable row level security;
alter table public.space_alert_mutes enable row level security;
alter table public.notifications enable row level security;
alter table private.devices enable row level security;

create policy notification_settings_select_own
on public.notification_settings
for select to authenticated
using (user_id = (select auth.uid()));

create policy notification_settings_update_own
on public.notification_settings
for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy alert_thresholds_select_own on public.alert_thresholds
for select to authenticated
using (user_id = (select auth.uid()));

create policy space_alert_mutes_select_own on public.space_alert_mutes
for select to authenticated
using (user_id = (select auth.uid()));

-- What a notification says of a transaction is readable as long as the
-- transaction is: an account hidden since then is hidden here too.
create policy notifications_select_own on public.notifications
for select to authenticated
using (
  user_id = (select auth.uid())
  and (
    transaction_id is null
    or exists (
      select 1 from public.transactions t
      where t.id = notifications.transaction_id
    )
  )
);

revoke all on public.notification_settings, public.alert_thresholds,
  public.space_alert_mutes, public.notifications
from anon, authenticated;
revoke all on private.devices from public, anon, authenticated;

grant select on public.notification_settings, public.alert_thresholds,
  public.space_alert_mutes
to authenticated;
grant update (discreet, budget_alerts, consent_reminders, change_requests,
  applied_changes, new_subscriptions, large_expense_cents)
on public.notification_settings to authenticated;
grant select (id, user_id, space_id, kind, payload, created_at, read_at)
on public.notifications to authenticated;

revoke execute on function
  private.create_notification_defaults(),
  private.forget_space_notifications(),
  private.request_push()
from public, anon, authenticated;

revoke execute on function
  public.set_alert_thresholds(uuid, integer[]),
  public.reset_alert_thresholds(uuid),
  public.set_space_alerts(uuid, boolean),
  public.mark_notifications_read(timestamptz),
  public.register_device(text, text),
  public.unregister_device(text)
from public, anon;

grant execute on function
  public.set_alert_thresholds(uuid, integer[]),
  public.reset_alert_thresholds(uuid),
  public.set_space_alerts(uuid, boolean),
  public.mark_notifications_read(timestamptz),
  public.register_device(text, text),
  public.unregister_device(text)
to authenticated;

revoke execute on function
  public.claim_notifications(integer),
  public.delete_devices(text[])
from public, anon, authenticated;

grant execute on function
  public.claim_notifications(integer),
  public.delete_devices(text[])
to service_role;

alter publication supabase_realtime add table public.notifications;
