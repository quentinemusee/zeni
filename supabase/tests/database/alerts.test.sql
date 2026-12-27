-- Large expenses, new subscriptions, consent reminders and the daily job
-- (milestone 8).
begin;

create extension if not exists pgtap with schema extensions;

select plan(35);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; Carol is outside. Alice's bank feeds
-- her current account, her savings account, her card and the joint account.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.m',
  date_trunc('month', current_date::timestamp)::date::text, true);

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member');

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
   currency, is_card, created_at)
select v.id::uuid, v.space::uuid, '33333333-3333-3333-3333-333333333333',
  v.name, v.kind::public.account_kind, v.name, 'EUR', v.name = 'Card',
  now() - interval '10 days'
from (values
  ('a0000000-0000-0000-0000-000000000001', current_setting('test.a_space'),
   'checking', 'Main'),
  ('a0000000-0000-0000-0000-000000000002', current_setting('test.a_space'),
   'savings', 'Savings'),
  ('a0000000-0000-0000-0000-000000000003', current_setting('test.a_space'),
   'checking', 'Card'),
  ('a0000000-0000-0000-0000-000000000004',
   '50000000-0000-0000-0000-000000000001', 'checking', 'Joint')
) as v (id, space, kind, name);

-- The time goes on by one hour with each sync.
select set_config('test.now', (now() - interval '5 days')::text, true);

-- A transaction the next sync brings.
create function pg_temp.bring(
  p_account integer,
  p_label text,
  p_amount bigint,
  p_booked_at date default current_date,
  p_status text default 'booked'
)
returns void
language plpgsql
as $$
begin
  perform public.bank_ingest_transactions(
    ('a0000000-0000-0000-0000-00000000000' || p_account)::uuid, null,
    jsonb_build_array(jsonb_build_object(
      'fingerprint', concat_ws('|', p_label, p_booked_at, p_status),
      'booked_at', p_booked_at, 'amount_cents', p_amount, 'currency', 'EUR',
      'raw_label', p_label, 'status', p_status))
  );
  update public.transactions
  set created_at = current_setting('test.now')::timestamptz
  where created_at = now();
end;
$$;

create function pg_temp.sync()
returns void
language plpgsql
as $$
begin
  perform set_config('test.now', (
    current_setting('test.now')::timestamptz + interval '30 minutes'
  )::text, true);
  update public.bank_connections
  set last_synced_at = current_setting('test.now')::timestamptz;
  perform public.evaluate_alerts('{33333333-3333-3333-3333-333333333333}');
  perform set_config('test.now', (
    current_setting('test.now')::timestamptz + interval '30 minutes'
  )::text, true);
end;
$$;

-- What each user was told since the last call.
create function pg_temp.told()
returns table (who text, kind text, space text, label text, amount integer)
language sql
as $$
  with told as (
    update public.notifications n
    set created_at = n.created_at - interval '1 day'
    where n.created_at = now()
    returning n.*
  )
  select split_part(u.email, '@', 1), t.kind::text, coalesce(s.name, 'own'),
    t.payload ->> 'label', (t.payload ->> 'amount_cents')::integer
  from told t
  join auth.users u on u.id = t.user_id
  left join public.spaces s on s.id = t.space_id
  order by 1, 4;
$$;

update public.notification_settings
set large_expense_cents = case user_id
  when '11111111-1111-1111-1111-111111111111' then 20000
  when '22222222-2222-2222-2222-222222222222' then 5000
  else 1 end;

-- ---------------------------------------------------------------------------
-- Large expenses
-- ---------------------------------------------------------------------------

select pg_temp.bring(1, 'CANAPE', -90000);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$, 'the first import is history, not news'
);

select pg_temp.bring(1, 'VELO', -20000);
select pg_temp.bring(1, 'CHAISE', -19999);
select pg_temp.bring(1, 'SALAIRE', 300000);
select pg_temp.bring(1, 'VIEILLE ARMOIRE', -50000, current_date - 60);
select pg_temp.bring(1, 'HOTEL', -70000, current_date, 'pending');
select pg_temp.sync();
select results_eq(
  $$select n.user_id, n.space_id, n.kind, n.payload
    from public.notifications n$$,
  $$select '11111111-1111-1111-1111-111111111111'::uuid,
      current_setting('test.a_space')::uuid,
      'large_expense'::public.notification_kind,
      jsonb_build_object(
        'transaction_id', t.id, 'account_id', t.account_id, 'label', 'VELO',
        'amount_cents', -20000, 'currency', 'EUR', 'booked_on', current_date)
    from public.transactions t where t.raw_label = 'VELO'$$,
  'a new booked expense at or above the limit is told, nothing else'
);
select isnt_empty($$select * from pg_temp.told()$$, 'once');
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$, 'and not again with the next sync'
);

select pg_temp.bring(1, 'HOTEL', -70000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'HOTEL', -70000)$$,
  'a pending expense is told once booked'
);

select pg_temp.bring(1, 'VERS LIVRET', -40000);
select pg_temp.bring(2, 'DE COMPTE COURANT', 40000);
select pg_temp.bring(2, 'FRAIS LIVRET', -40000, current_date - 5);
select pg_temp.bring(1, 'ASSURANCE VIE', -45000);
update public.transaction_splits s
set category_id = private.system_category(s.space_id, 'savings')
from public.transactions t
where t.id = s.transaction_id and t.raw_label = 'ASSURANCE VIE';
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'internal transfers, savings and savings accounts are no expenses'
);

-- A card purchase, in the card first, then in the current account.
select pg_temp.bring(3, 'CB TELE', -60000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'CB TELE', -60000)$$,
  'a card purchase is an expense'
);
select pg_temp.bring(1, 'PAIEMENT CB TELE', -60000);
select pg_temp.bring(1, 'PAIEMENT CB VELO 2', -61000);
select pg_temp.bring(3, 'CB VELO 2', -61000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'PAIEMENT CB VELO 2', -61000)$$,
  'the card and the current account tell the same purchase once'
);
select results_eq(
  $$select t.raw_label, n.payload ->> 'account_id'
    from public.notifications n
    join public.transactions t on t.id = n.transaction_id
    where n.payload ->> 'label' = 'CB TELE'$$,
  $$values ('PAIEMENT CB TELE', 'a0000000-0000-0000-0000-000000000001')$$,
  'the notification follows the transaction the app keeps'
);

-- What each member sees.
insert into public.account_visibilities (account_id, space_id, level)
values ('a0000000-0000-0000-0000-000000000001',
  '50000000-0000-0000-0000-000000000001', 'balance');
select pg_temp.bring(1, 'LAVE LINGE', -30000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'LAVE LINGE', -30000)$$,
  'a balance shown to Bob tells him no expense'
);
update public.account_visibilities set level = 'full';
select pg_temp.bring(1, 'FRIGO', -31000);
select pg_temp.bring(1, 'COURSES', -6000);
select pg_temp.bring(4, 'PLOMBIER', -7000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values
    ('alice', 'large_expense', 'own', 'FRIGO', -31000),
    ('bob', 'large_expense', 'Home', 'COURSES', -6000),
    ('bob', 'large_expense', 'Home', 'FRIGO', -31000),
    ('bob', 'large_expense', 'Home', 'PLOMBIER', -7000)$$,
  'who sees the details of an account is told, each with their own limit'
);
update public.notification_settings set large_expense_cents = null
where user_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.bring(4, 'CHAUDIERE', -80000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'Home', 'CHAUDIERE', -80000)$$,
  'without a limit, nobody is told'
);

-- An account the connection starts to give.
insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, created_at)
values ('a0000000-0000-0000-0000-000000000005',
  current_setting('test.a_space')::uuid,
  '33333333-3333-3333-3333-333333333333', 'New', 'checking', 'New', 'EUR',
  current_setting('test.now')::timestamptz);
select pg_temp.bring(5, 'ANCIEN ACHAT', -90000);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'the first import of a new account is history too'
);
select pg_temp.bring(5, 'NOUVEL ACHAT', -90000);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'NOUVEL ACHAT', -90000)$$,
  'then its expenses are news'
);

-- An evaluation that failed.
alter table public.notifications rename to notifications_away;
select pg_temp.bring(1, 'MATELAS', -50000);
select pg_temp.sync();
alter table public.notifications_away rename to notifications;
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'large_expense', 'own', 'MATELAS', -50000)$$,
  'what a failed evaluation missed is told by the next one'
);

-- ---------------------------------------------------------------------------
-- New subscriptions
-- ---------------------------------------------------------------------------

update public.notification_settings set large_expense_cents = null;

-- p_label paid on the same day of the p_months months before the current one.
create function pg_temp.subscribe(
  p_account integer,
  p_label text,
  p_amount bigint,
  p_months integer[] default '{3,2,1}'
)
returns void
language sql
as $$
  select pg_temp.bring(p_account, p_label, p_amount,
    (current_setting('test.m')::date - make_interval(months => n) + interval '4 days')::date)
  from unnest(p_months) n;
$$;

delete from private.series_baselines;
delete from private.known_series;

-- More than a month of history before the oldest subscription.
select pg_temp.bring(4, 'OUVERTURE',  -100,
  (current_setting('test.m')::date - interval '12 months')::date);
select pg_temp.subscribe(4, 'GYMCLUB', -3000);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'the first evaluation of a space only learns its subscriptions'
);
select results_eq(
  $$select signature, currency from private.known_series$$,
  $$values ('GYMCLUB', 'EUR')$$,
  'and remembers them'
);

select pg_temp.subscribe(4, 'STREAMINGCO', -1349);
select pg_temp.subscribe(4, 'PARKINGCO', -5000, '{6,3,2,1}');
select pg_temp.subscribe(4, 'LOCATAIRE', 60000);
select pg_temp.bring(4, 'LOCATAIRE', -500, current_setting('test.m')::date);
select pg_temp.subscribe(4, 'DEUXFOIS', -1000, '{2,1}');
select pg_temp.bring(4, 'STREAMINGCO', -1449, current_setting('test.m')::date);
select pg_temp.sync();
select results_eq(
  $$select n.user_id, n.space_id, n.kind, n.payload
    from public.notifications n
    where n.created_at = now()
    order by n.user_id$$,
  $$select u::uuid, '50000000-0000-0000-0000-000000000001'::uuid,
      'new_subscription'::public.notification_kind,
      jsonb_build_object('transaction_id', t.id, 'label', 'STREAMINGCO',
        'amount_cents', -1449, 'currency', 'EUR')
    from unnest(array['11111111-1111-1111-1111-111111111111',
      '22222222-2222-2222-2222-222222222222']) u
    join public.transactions t on t.amount_cents = -1449$$,
  'a new recurring expense is told to every member, with its latest payment'
);
select isnt_empty($$select * from pg_temp.told()$$, 'once');
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$, 'and not again with the next sync'
);

delete from public.notifications;
update public.transactions set signature = 'STREAMINGCO WEB'
where signature = 'STREAMINGCO';
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'a known subscription read under another name is not new'
);
select isnt_empty(
  $$select 1 from private.known_series where signature = 'STREAMINGCO WEB'$$,
  'its new name is remembered'
);

update public.notification_settings set new_subscriptions = false
where user_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.subscribe(4, 'JOURNALCO', -900);
select pg_temp.sync();
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('alice', 'new_subscription', 'Home', 'JOURNALCO', -900)$$,
  'who turned them off is not told'
);

-- Two more accounts: one with a year of history, one with three months.
insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency)
select ('a0000000-0000-0000-0000-00000000000' || n)::uuid,
  current_setting('test.a_space')::uuid,
  '33333333-3333-3333-3333-333333333333', 'New ' || n, 'checking',
  'New ' || n, 'EUR'
from generate_series(6, 7) n;
select pg_temp.bring(6, 'UN AN', -100,
  (current_setting('test.m')::date - interval '12 months')::date);
select pg_temp.subscribe(6, 'TELEPHONECO', -2000);
select pg_temp.bring(7, 'TROIS MOIS', -100,
  (current_setting('test.m')::date - interval '3 months')::date);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'the subscriptions of a new account are not new'
);
select pg_temp.subscribe(7, 'MUTUELLECO', -4000);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'nor one whose earlier payments may be out of the history'
);

-- An account that moves to another space, known subscriptions included.
delete from public.notifications;
select private.move_account('a0000000-0000-0000-0000-000000000004',
  current_setting('test.a_space')::uuid);
select pg_temp.sync();
select is_empty(
  $$select * from pg_temp.told()$$,
  'an account that changes space brings nothing new'
);

-- ---------------------------------------------------------------------------
-- Expiring consents
-- ---------------------------------------------------------------------------

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at, status)
select ('c0000000-0000-0000-0000-00000000000' || v.n)::uuid, v.owner::uuid,
  'enable_banking', 'Bank ' || v.n, 'FR', now() + v.left_,
  v.status::public.bank_connection_status
from (values
  (1, '11111111-1111-1111-1111-111111111111', interval '7 days', 'active'),
  (2, '11111111-1111-1111-1111-111111111111', interval '7 days 1 hour',
   'active'),
  (3, '11111111-1111-1111-1111-111111111111', interval '-1 minute', 'active'),
  (4, '11111111-1111-1111-1111-111111111111', interval '2 days', 'revoked'),
  (5, '22222222-2222-2222-2222-222222222222', interval '25 hours', 'active'),
  (6, '44444444-4444-4444-4444-444444444444', interval '2 days', 'active')
) as v (n, owner, left_, status);
update public.notification_settings set consent_reminders = false
where user_id = '44444444-4444-4444-4444-444444444444';

select private.remind_consents();
select private.remind_consents();
select results_eq(
  $$select user_id, space_id, payload from public.notifications
    where kind = 'consent_expiring' order by payload ->> 'connection_id'$$,
  $$values
    ('11111111-1111-1111-1111-111111111111'::uuid, null::uuid,
     jsonb_build_object(
       'connection_id', 'c0000000-0000-0000-0000-000000000001',
       'institution_name', 'Bank 1', 'expires_at', now() + interval '7 days',
       'days_left', 7)),
    ('22222222-2222-2222-2222-222222222222', null,
     jsonb_build_object(
       'connection_id', 'c0000000-0000-0000-0000-000000000005',
       'institution_name', 'Bank 5', 'expires_at', now() + interval '25 hours',
       'days_left', 2))$$,
  'the owner is reminded once a day of an active consent about to expire'
);

update public.notifications
set created_at = now() - interval '1 day',
    read_at = case when user_id = '22222222-2222-2222-2222-222222222222'
      then now() end
where kind = 'consent_expiring';
select private.remind_consents();
select results_eq(
  $$select right(payload ->> 'connection_id', 1), created_at = now(),
      read_at is not null
    from public.notifications
    where kind = 'consent_expiring' order by 1, 2$$,
  $$values ('1', true, false), ('5', false, true), ('5', true, false)$$,
  'the next day a new reminder replaces the unread one'
);

update public.bank_connections set last_synced_at = now()
where id = 'c0000000-0000-0000-0000-000000000001';
select is(
  (select count(*) from public.notifications
   where connection_id = 'c0000000-0000-0000-0000-000000000001'), 1::bigint,
  'a sync leaves the reminder'
);
update public.bank_connections
set consent_expires_at = now() + interval '180 days'
where id in ('c0000000-0000-0000-0000-000000000001',
  'c0000000-0000-0000-0000-000000000005');
select results_eq(
  $$select read_at is not null from public.notifications
    where kind = 'consent_expiring'$$,
  $$values (true)$$,
  'a renewed consent takes its unread reminders away'
);
update public.bank_connections
set consent_expires_at = now() + interval '3 days'
where id = 'c0000000-0000-0000-0000-000000000001';
select private.remind_consents();
update public.bank_connections set status = 'expired'
where id = 'c0000000-0000-0000-0000-000000000001';
select is_empty(
  $$select 1 from public.notifications
    where connection_id = 'c0000000-0000-0000-0000-000000000001'$$,
  'so does a consent that is no longer active'
);

-- ---------------------------------------------------------------------------
-- Every day
-- ---------------------------------------------------------------------------

select results_eq(
  $$select schedule, command from cron.job where jobname = 'notify-daily'$$,
  $$values ('0 7 * * *', 'select private.run_daily_notifications()')$$,
  'the daily job is planned'
);

delete from public.notifications;
-- Told on the first days of a month only (see month_ended.test.sql).
update public.notification_settings set monthly_summaries = false;
insert into public.notifications (user_id, kind, payload, created_at)
values
  ('11111111-1111-1111-1111-111111111111', 'change_applied', '{}',
   now() - interval '91 days'),
  ('11111111-1111-1111-1111-111111111111', 'change_applied', '{}',
   now() - interval '89 days');
update public.bank_connections
set consent_expires_at = now() + interval '3 days', status = 'active'
where id = 'c0000000-0000-0000-0000-000000000001';
select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');
create temporary table pushes on commit drop as
select id from net.http_request_queue;
select private.run_daily_notifications();
select results_eq(
  $$select kind, (now() - created_at)::text from public.notifications
    order by created_at$$,
  $$values
    ('change_applied'::public.notification_kind, '89 days'),
    ('consent_expiring', '00:00:00')$$,
  'it reminds of consents and forgets what is older than 90 days'
);
select is(
  (select count(*) from net.http_request_queue
   where id not in (select id from pushes)
     and url = 'https://project.test/functions/v1/notify'), 1::bigint,
  'then pushes'
);

create or replace function private.remind_consents()
returns void language plpgsql as $$
begin
  raise exception 'broken';
end;
$$;
insert into public.notifications (user_id, kind, payload, created_at)
values ('11111111-1111-1111-1111-111111111111', 'change_applied', '{}',
  now() - interval '91 days');
select private.run_daily_notifications();
select is_empty(
  $$select 1 from public.notifications
    where created_at < now() - interval '90 days'$$,
  'a part that fails does not stop the next'
);

select * from finish();
rollback;
