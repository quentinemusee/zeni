-- Notification settings, thresholds, inbox and devices (milestone 8).
begin;

create extension if not exists pgtap with schema extensions;

select plan(60);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; Carol is outside. Alice has an
-- account whose details she shows in Home.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member');

-- One budget in Alice's personal space, one in Home.
insert into public.budgets (id, space_id, category_id, currency)
values
  ('b0000000-0000-0000-0000-000000000001',
   current_setting('test.a_space')::uuid, null, 'EUR'),
  ('b0000000-0000-0000-0000-000000000002',
   '50000000-0000-0000-0000-000000000001', (
     select id from public.categories
     where space_id = '50000000-0000-0000-0000-000000000001'
       and name_key = 'groceries'
   ), 'EUR');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values (
  '33333333-3333-3333-3333-333333333333',
  '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank', 'FR',
  now() + interval '180 days'
);
insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency)
values (
  'a0000000-0000-0000-0000-000000000001',
  current_setting('test.a_space')::uuid,
  '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main', 'EUR'
);
insert into public.account_visibilities (account_id, space_id, level)
values ('a0000000-0000-0000-0000-000000000001',
  '50000000-0000-0000-0000-000000000001', 'full');
insert into public.transactions
  (id, account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
values ('e0000000-0000-0000-0000-000000000001',
  'a0000000-0000-0000-0000-000000000001', 'f1', '2026-12-20', -90000, 'EUR',
  'CANAPE', 'booked');

-- ---------------------------------------------------------------------------
-- What clients may touch
-- ---------------------------------------------------------------------------

select results_eq(
  $$
    select t, p
    from unnest(array['alert_thresholds', 'notification_settings',
      'notifications', 'space_alert_mutes']) t
    cross join unnest(array['DELETE', 'INSERT', 'SELECT', 'UPDATE']) p
    where has_table_privilege('authenticated', 'public.' || t, p)
      or (p <> 'DELETE'
        and has_any_column_privilege('authenticated', 'public.' || t, p))
    order by t, p
  $$,
  $$values
    ('alert_thresholds', 'SELECT'),
    ('notification_settings', 'SELECT'),
    ('notification_settings', 'UPDATE'),
    ('notifications', 'SELECT'),
    ('space_alert_mutes', 'SELECT')$$,
  'users read the notification tables and write settings only'
);

select is_empty(
  $$
    select t, p
    from unnest(array['alert_thresholds', 'notification_settings',
      'notifications', 'space_alert_mutes']) t
    cross join unnest(array['DELETE', 'INSERT', 'SELECT', 'UPDATE',
      'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege('anon', 'public.' || t, p)
      or (p in ('INSERT', 'SELECT', 'UPDATE', 'REFERENCES')
        and has_any_column_privilege('anon', 'public.' || t, p))
  $$,
  'signed out, nothing is reachable'
);

select results_eq(
  $$
    select r, f.oid::regprocedure::text
    from pg_proc f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where f.pronamespace = 'public'::regnamespace
      and f.proname in ('set_alert_thresholds', 'reset_alert_thresholds',
        'set_space_alerts', 'mark_notifications_read', 'register_device',
        'unregister_device', 'claim_notifications', 'delete_devices')
      and has_function_privilege(r, f.oid, 'execute')
      and not (r = 'service_role'
        and has_function_privilege('authenticated', f.oid, 'execute'))
    order by 1, 2
  $$,
  $$values
    ('authenticated', 'mark_notifications_read(timestamp with time zone)'),
    ('authenticated', 'register_device(text,text)'),
    ('authenticated', 'reset_alert_thresholds(uuid)'),
    ('authenticated', 'set_alert_thresholds(uuid,integer[])'),
    ('authenticated', 'set_space_alerts(uuid,boolean)'),
    ('authenticated', 'unregister_device(text)'),
    ('service_role', 'claim_notifications(integer)'),
    ('service_role', 'delete_devices(text[])')$$,
  'users call their own functions, the server those of the pushes'
);

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select results_eq(
  $$select user_id, discreet, budget_alerts, consent_reminders,
      change_requests, applied_changes, new_subscriptions, large_expense_cents
    from public.notification_settings$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, false, true, true,
    true, true, true, null::bigint)$$,
  'settings come with the profile; users read their own only'
);

select lives_ok(
  $$update public.notification_settings
    set discreet = true, budget_alerts = false, consent_reminders = false,
      change_requests = false, applied_changes = false,
      new_subscriptions = false, large_expense_cents = 20000$$,
  'every setting can be changed'
);

select throws_ok(
  $$update public.notification_settings set large_expense_cents = 0$$,
  '23514', null,
  'the limit of a large expense is positive'
);

select throws_ok(
  $$update public.notification_settings
    set user_id = '44444444-4444-4444-4444-444444444444'$$,
  '42501', null,
  'settings cannot be given to someone else'
);

select throws_ok(
  $$update public.notification_settings set updated_at = now()$$,
  '42501', null,
  'the server dates the changes'
);

select throws_ok(
  $$insert into public.notification_settings (user_id)
    values ('11111111-1111-1111-1111-111111111111')$$,
  '42501', null,
  'settings cannot be inserted'
);

select throws_ok(
  $$delete from public.notification_settings$$,
  '42501', null,
  'settings cannot be deleted'
);

reset role;

select results_eq(
  $$select user_id, discreet, large_expense_cents
    from public.notification_settings order by user_id$$,
  $$values
    ('11111111-1111-1111-1111-111111111111'::uuid, true, 20000::bigint),
    ('22222222-2222-2222-2222-222222222222'::uuid, false, null),
    ('44444444-4444-4444-4444-444444444444'::uuid, false, null)$$,
  'changing settings leaves those of the others alone'
);

-- ---------------------------------------------------------------------------
-- Thresholds
-- ---------------------------------------------------------------------------

set local role authenticated;

select results_eq(
  $$select user_id, budget_id, percents from public.alert_thresholds$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, null::uuid,
    array[80, 100])$$,
  'the template starts with 80 and 100 %'
);

select public.set_alert_thresholds(null, array[100, 50, 120, 50]);
select results_eq(
  $$select budget_id, percents from public.alert_thresholds$$,
  $$values (null::uuid, array[50, 100, 120])$$,
  'the template is replaced, sorted and without duplicates'
);

select public.set_alert_thresholds(
  'b0000000-0000-0000-0000-000000000001', array[90]);
select public.set_alert_thresholds(
  'b0000000-0000-0000-0000-000000000002', '{}');
select results_eq(
  $$select budget_id, percents from public.alert_thresholds
    order by budget_id nulls first$$,
  $$values
    (null::uuid, array[50, 100, 120]),
    ('b0000000-0000-0000-0000-000000000001', array[90]),
    ('b0000000-0000-0000-0000-000000000002', '{}')$$,
  'a budget has its own thresholds, or none at all'
);

select public.set_alert_thresholds(
  'b0000000-0000-0000-0000-000000000001', array[999, 1]);
select results_eq(
  $$select percents from public.alert_thresholds
    where budget_id = 'b0000000-0000-0000-0000-000000000001'$$,
  $$values (array[1, 999])$$,
  'thresholds go from 1 to 999 %'
);

select throws_ok(
  $$select public.set_alert_thresholds(null, array[0, 80])$$,
  '22023', null, 'a threshold of 0 % is refused'
);
select throws_ok(
  $$select public.set_alert_thresholds(null, array[1000])$$,
  '22023', null, 'a threshold above 999 % is refused'
);
select throws_ok(
  $$select public.set_alert_thresholds(null, array[80, null])$$,
  '22023', null, 'an unknown threshold is refused'
);
select throws_ok(
  $$select public.set_alert_thresholds(null, null)$$,
  '22023', null, 'thresholds are required'
);
select throws_ok(
  $$select public.set_alert_thresholds(null,
      array[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])$$,
  '22023', null, 'more than ten thresholds are refused'
);
select lives_ok(
  $$select public.set_alert_thresholds(null,
      array[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10])$$,
  'duplicates do not count in the ten'
);

select throws_ok(
  $$insert into public.alert_thresholds (user_id, percents)
    values ('11111111-1111-1111-1111-111111111111', '{80}')$$,
  '42501', null, 'thresholds are only set through the function'
);

-- Bob is a member of Home, not of Alice's personal space.
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.set_alert_thresholds(
      'b0000000-0000-0000-0000-000000000001', array[80])$$,
  '42501', null, 'the budgets of other spaces are out of reach'
);
select public.set_alert_thresholds(
  'b0000000-0000-0000-0000-000000000002', array[60]);
select results_eq(
  $$select budget_id, percents from public.alert_thresholds
    order by budget_id nulls first$$,
  $$values
    (null::uuid, array[80, 100]),
    ('b0000000-0000-0000-0000-000000000002', array[60])$$,
  'each member has their own thresholds for a common budget'
);
select public.reset_alert_thresholds('b0000000-0000-0000-0000-000000000002');
select public.reset_alert_thresholds('b0000000-0000-0000-0000-000000000001');
select results_eq(
  $$select budget_id, percents from public.alert_thresholds$$,
  $$values (null::uuid, array[80, 100])$$,
  'a budget follows the template again; resetting an unknown one is harmless'
);
select throws_ok(
  $$select public.reset_alert_thresholds(null)$$,
  '22023', null, 'the template itself cannot be reset'
);

reset role;
select is(
  (select count(*) from public.alert_thresholds
   where user_id = '11111111-1111-1111-1111-111111111111'), 3::bigint,
  'resetting leaves the thresholds of the others alone'
);

-- ---------------------------------------------------------------------------
-- Muted spaces
-- ---------------------------------------------------------------------------

set local role authenticated;

select public.set_space_alerts('50000000-0000-0000-0000-000000000001', false);
select public.set_space_alerts('50000000-0000-0000-0000-000000000001', false);
select results_eq(
  $$select user_id, space_id from public.space_alert_mutes$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid,
    '50000000-0000-0000-0000-000000000001'::uuid)$$,
  'a member mutes the alerts of a space'
);
select throws_ok(
  $$select public.set_space_alerts(current_setting('test.a_space')::uuid,
      false)$$,
  '42501', null, 'only a member has alerts to mute'
);
select throws_ok(
  $$select public.set_space_alerts('50000000-0000-0000-0000-000000000001',
      null)$$,
  '22023', null, 'alerts are on or off'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select is_empty(
  $$select 1 from public.space_alert_mutes$$,
  'the others do not know who muted a space'
);
select public.set_space_alerts('50000000-0000-0000-0000-000000000001', true);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select isnt_empty(
  $$select 1 from public.space_alert_mutes$$,
  'turning them on is for oneself only'
);
select public.set_space_alerts('50000000-0000-0000-0000-000000000001', true);
select is_empty(
  $$select 1 from public.space_alert_mutes$$,
  'alerts can be turned on again'
);

-- ---------------------------------------------------------------------------
-- Inbox
-- ---------------------------------------------------------------------------

reset role;
insert into public.notifications
  (id, user_id, space_id, kind, payload, created_at)
values
  ('d0000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', null, 'consent_expiring',
   '{"connection_id": "33333333-3333-3333-3333-333333333333"}',
   now() - interval '2 hours'),
  ('d0000000-0000-0000-0000-000000000002',
   '11111111-1111-1111-1111-111111111111',
   '50000000-0000-0000-0000-000000000001', 'budget_threshold', (
     select jsonb_build_object('budget_id', b.id, 'category_id', b.category_id)
     from public.budgets b
     where b.id = 'b0000000-0000-0000-0000-000000000002'
   ), now() - interval '1 hour'),
  ('d0000000-0000-0000-0000-000000000003',
   '22222222-2222-2222-2222-222222222222',
   '50000000-0000-0000-0000-000000000001', 'large_expense',
   '{"transaction_id": "e0000000-0000-0000-0000-000000000001"}',
   now() - interval '30 minutes');

select ok(
  exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public' and tablename = 'notifications'
  ),
  'the inbox is live'
);

select throws_ok(
  $$insert into public.notifications (user_id, space_id, kind, payload)
    values ('22222222-2222-2222-2222-222222222222', null, 'large_expense',
      '{"transaction_id": "e0000000-0000-0000-0000-000000000001"}')$$,
  '23505', null, 'a transaction is told once to a user'
);

set local role authenticated;

select results_eq(
  $$select id, space_id, kind, payload, read_at from public.notifications$$,
  $$values ('d0000000-0000-0000-0000-000000000003'::uuid,
    '50000000-0000-0000-0000-000000000001'::uuid,
    'large_expense'::public.notification_kind,
    '{"transaction_id": "e0000000-0000-0000-0000-000000000001"}'::jsonb,
    null::timestamptz)$$,
  'Bob reads his own notifications only'
);
select throws_ok(
  $$select pushed_at from public.notifications$$,
  '42501', null, 'what the server keeps for itself is not readable'
);
select throws_ok(
  $$insert into public.notifications (user_id, kind, payload)
    values ('22222222-2222-2222-2222-222222222222', 'change_request', '{}')$$,
  '42501', null, 'users write no notification'
);
select throws_ok(
  $$update public.notifications set read_at = now()$$,
  '42501', null, 'notifications are only read through the function'
);
select throws_ok(
  $$delete from public.notifications$$,
  '42501', null, 'users delete no notification'
);

select public.mark_notifications_read(now());

reset role;
delete from public.account_visibilities;
set local role authenticated;
select is_empty(
  $$select 1 from public.notifications$$,
  'an account hidden since then takes its notifications away'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select is(
  (select count(*) from public.notifications where read_at is null), 2::bigint,
  'marking as read leaves the notifications of the others alone'
);
select public.mark_notifications_read(now() - interval '2 hours');
select results_eq(
  $$select id from public.notifications where read_at is not null$$,
  $$values ('d0000000-0000-0000-0000-000000000001'::uuid)$$,
  'what arrived after p_until stays unread'
);

-- ---------------------------------------------------------------------------
-- Devices
-- ---------------------------------------------------------------------------

select public.register_device('phone-1', 'fr');
select public.register_device('phone-1', 'en');
select public.register_device('phone-2', 'fr');

select throws_ok(
  $$select 1 from private.devices$$,
  '42501', null, 'users cannot read tokens'
);
select throws_ok(
  $$select public.register_device('', 'fr')$$,
  '22023', null, 'a device needs a token'
);
select throws_ok(
  $$select public.register_device('phone-3', 'de')$$,
  '22023', null, 'a device speaks French or English'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.unregister_device('phone-1');
select public.unregister_device('unknown');
select public.register_device('phone-2', 'en');

reset role;
select results_eq(
  $$select token, user_id, locale from private.devices order by token$$,
  $$values
    ('phone-1', '11111111-1111-1111-1111-111111111111'::uuid, 'en'),
    ('phone-2', '22222222-2222-2222-2222-222222222222'::uuid, 'en')$$,
  'a phone keeps its last user and language; nobody removes one of others'
);

set local role authenticated;
select public.unregister_device('phone-2');
reset role;
select results_eq(
  $$select token from private.devices$$,
  $$values ('phone-1')$$,
  'a user stops the pushes to their phone'
);

-- ---------------------------------------------------------------------------
-- Pushing
-- ---------------------------------------------------------------------------

select public.register_device('phone-4', 'fr')
from set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
insert into public.notifications (id, user_id, kind, payload, created_at)
values
  ('d0000000-0000-0000-0000-000000000004',
   '11111111-1111-1111-1111-111111111111', 'change_applied', '{}',
   now() - interval '25 hours'),
  ('d0000000-0000-0000-0000-000000000005',
   '44444444-4444-4444-4444-444444444444', 'change_applied', '{}',
   now() - interval '10 minutes'),
  ('d0000000-0000-0000-0000-000000000006',
   '44444444-4444-4444-4444-444444444444', 'change_request', '{}',
   now() - interval '5 minutes');

set local role service_role;
select results_eq(
  $$select id, kind, space_id, payload ->> 'budget_id', space_name,
      category_key, category_name, discreet, devices
    from public.claim_notifications(2)$$,
  $$values
    ('d0000000-0000-0000-0000-000000000002'::uuid,
     'budget_threshold'::public.notification_kind,
     '50000000-0000-0000-0000-000000000001'::uuid,
     'b0000000-0000-0000-0000-000000000002', 'Home', 'groceries', null::text,
     true,
     '[{"token": "phone-1", "locale": "en"},
       {"token": "phone-4", "locale": "fr"}]'::jsonb),
    ('d0000000-0000-0000-0000-000000000005', 'change_applied', null, null,
     null, null, null, false, '[]')$$,
  'unread notifications of the day are claimed with their texts'' needs'
);
select results_eq(
  $$select id from public.claim_notifications()$$,
  $$values ('d0000000-0000-0000-0000-000000000006'::uuid)$$,
  'a notification is claimed once; read and old ones never are'
);
select is_empty(
  $$select 1 from public.claim_notifications()$$,
  'nothing is left to push'
);
select public.delete_devices(array['phone-1', 'unknown']);
reset role;
select results_eq(
  $$select token from private.devices$$,
  $$values ('phone-4')$$,
  'the phones FCM no longer knows are forgotten'
);

create temporary table pushes on commit drop as
select id from net.http_request_queue;
select lives_ok(
  $$select private.request_push()$$,
  'a push without the Vault secrets does nothing'
);
select is_empty(
  $$select 1 from net.http_request_queue
    where id not in (select id from pushes)$$,
  'no request leaves without the Vault secrets'
);
select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');
select private.request_push();
select results_eq(
  $$select url, headers ->> 'x-cron-secret' from net.http_request_queue
    where id not in (select id from pushes)$$,
  $$values ('https://project.test/functions/v1/notify', 'cron-secret')$$,
  'a push asks the Edge Function, with the cron secret'
);

-- ---------------------------------------------------------------------------
-- What goes with what
-- ---------------------------------------------------------------------------

insert into public.space_alert_mutes (user_id, space_id)
values ('22222222-2222-2222-2222-222222222222',
  '50000000-0000-0000-0000-000000000001');
insert into public.alert_thresholds (user_id, budget_id, percents)
values ('22222222-2222-2222-2222-222222222222',
  'b0000000-0000-0000-0000-000000000002', '{70}');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.leave_space('50000000-0000-0000-0000-000000000001');
reset role;

select is_empty(
  $$
    select 1 from public.space_alert_mutes
    union all
    select 1 from public.notifications
    where user_id = '22222222-2222-2222-2222-222222222222'
    union all
    select 1 from public.alert_thresholds
    where user_id = '22222222-2222-2222-2222-222222222222'
      and budget_id is not null
  $$,
  'leaving a space forgets its mute, notifications and thresholds'
);
select is(
  (select count(*) from public.notifications
   where user_id = '11111111-1111-1111-1111-111111111111'), 3::bigint,
  'the members who stay keep theirs'
);

delete from public.budgets where id = 'b0000000-0000-0000-0000-000000000002';
select results_eq(
  $$select id from public.notifications
    where user_id = '11111111-1111-1111-1111-111111111111' order by id$$,
  $$values
    ('d0000000-0000-0000-0000-000000000001'::uuid),
    ('d0000000-0000-0000-0000-000000000004')$$,
  'a deleted budget takes its notifications away'
);
select is_empty(
  $$select 1 from public.alert_thresholds
    where budget_id = 'b0000000-0000-0000-0000-000000000002'$$,
  'and its thresholds'
);
delete from public.bank_connections;
select results_eq(
  $$select id from public.notifications
    where user_id = '11111111-1111-1111-1111-111111111111'$$,
  $$values ('d0000000-0000-0000-0000-000000000004'::uuid)$$,
  'a removed connection takes its reminders away'
);

select * from finish();
rollback;
