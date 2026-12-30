-- What all users share on the server is not at the mercy of one of them:
-- the lock and the words of a bank, the push run, the room in the database,
-- what the other spaces know.
begin;

create extension if not exists pgtap with schema extensions;

select plan(27);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; Carol is nobody to them. Alice and
-- Carol are both at Mock Bank.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config('test.a_space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.c_space', id::text, true) from public.spaces
where personal_owner_id = '44444444-4444-4444-4444-444444444444';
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
values
  ('33333333-3333-3333-3333-333333333331',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days'),
  ('33333333-3333-3333-3333-333333333334',
   '44444444-4444-4444-4444-444444444444', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, balance_cents, balance_at)
values
  ('a0000000-0000-0000-0000-000000000001',
   current_setting('test.a_space')::uuid,
   '33333333-3333-3333-3333-333333333331', 'ref-a', 'checking', 'Alice',
   'EUR', 0, now() - interval '10 days'),
  ('a0000000-0000-0000-0000-000000000002',
   current_setting('test.a_space')::uuid, null, null, 'checking', 'By hand',
   'EUR', 0, now() - interval '10 days'),
  ('a0000000-0000-0000-0000-000000000004',
   current_setting('test.c_space')::uuid,
   '33333333-3333-3333-3333-333333333334', 'ref-c', 'checking', 'Carol',
   'EUR', 0, now() - interval '10 days');

-- A line of a file, some days ago, added whatever the account holds.
create function pg_temp.line(n integer, days_ago integer, label text)
returns jsonb
language sql
as $$
  select jsonb_build_object('line', n, 'booked_at', current_date - days_ago,
    'amount_cents', -1000 - n, 'raw_label', label, 'choice', 'add');
$$;

create function pg_temp.as_user(p_user text)
returns void
language sql
as $$
  select set_config('request.jwt.claims', jsonb_build_object(
    'sub', case p_user
      when 'alice' then '11111111-1111-1111-1111-111111111111'
      when 'bob' then '22222222-2222-2222-2222-222222222222'
      else '44444444-4444-4444-4444-444444444444' end,
    'role', 'authenticated')::text, true);
$$;

-- ---------------------------------------------------------------------------
-- A file leaves the bank alone
-- ---------------------------------------------------------------------------

-- What the bank gave to Carol, and a word the bank adds to its labels.
insert into public.transactions
  (account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
values ('a0000000-0000-0000-0000-000000000004', 'carol-1', current_date - 3,
  -4200, 'EUR', 'CARREFOUR MARKET', 'booked');
select private.refresh_signatures('Mock Bank');
insert into private.label_noise (institution_name, token)
values ('Mock Bank', 'PAIEMENT');

select is(
  (select signature from public.transactions where fingerprint = 'carol-1'),
  'CARREFOUR MARKET',
  'the bank names a merchant of Carol'
);

set local role authenticated;
select pg_temp.as_user('alice');
select is(
  public.import_lines('10000000-0000-0000-0000-000000000001',
    'a0000000-0000-0000-0000-000000000001',
    jsonb_build_array(
      pg_temp.line(1, 9, 'AAA MARKET'), pg_temp.line(2, 8, 'BBB MARKET'),
      pg_temp.line(3, 7, 'CCC MARKET'), pg_temp.line(4, 6, 'DDD MARKET'),
      pg_temp.line(5, 5, 'PAIEMENT BOULANGERIE'))),
  5,
  'Alice imports a file into her account of the same bank'
);
reset role;

select is(
  (select signature from public.transactions where fingerprint = 'carol-1'),
  'CARREFOUR MARKET',
  'the lines of a file do not rename the merchants of the other users'
);
select is_empty(
  $$select token from private.label_context
    where institution_name = 'Mock Bank'$$,
  'nor teach words to the bank'
);
select is(
  (select signature from public.transactions
   where raw_label = 'PAIEMENT BOULANGERIE'),
  'BOULANGERIE',
  'a line of a file is read with the words of the bank as they are'
);
select private.refresh_signatures('Mock Bank');
select is(
  (select signature from public.transactions where fingerprint = 'carol-1'),
  'CARREFOUR MARKET',
  'even when the bank is measured again'
);
select is_empty(
  $$select 1 from pg_catalog.pg_locks l
    where l.locktype = 'advisory'
      and l.classid = hashtext('bank_ingest_transactions')::oid$$,
  'a file does not take the lock of the bank'
);

set local role authenticated;
select pg_temp.as_user('alice');
select lives_ok(
  $$select public.undo_import('10000000-0000-0000-0000-000000000001')$$,
  'an import is undone'
);
reset role;
select is_empty(
  $$select 1 from pg_catalog.pg_locks l
    where l.locktype = 'advisory'
      and l.classid = hashtext('bank_ingest_transactions')::oid$$,
  'without the lock of the bank either'
);

-- ---------------------------------------------------------------------------
-- Room in the database
-- ---------------------------------------------------------------------------

-- Alice already brought nearly all she may.
insert into public.account_imports
  (id, account_id, imported_by, first_on, last_on, added_count,
   counted_until, old_balance_cents)
values ('10000000-0000-0000-0000-000000000009',
  'a0000000-0000-0000-0000-000000000002',
  '11111111-1111-1111-1111-111111111111', current_date - 400,
  current_date - 300, private.imported_lines_max() - 1, current_date - 300, 0);

set local role authenticated;
select pg_temp.as_user('alice');
select throws_ok(
  $$select public.import_lines('10000000-0000-0000-0000-000000000002',
      'a0000000-0000-0000-0000-000000000001',
      jsonb_build_array(pg_temp.line(1, 9, 'ONE'), pg_temp.line(2, 8, 'TWO')))$$,
  '22023', 'too many lines from files',
  'a user stores no more lines from files than the ceiling'
);
select is(
  public.import_lines('10000000-0000-0000-0000-000000000003',
    'a0000000-0000-0000-0000-000000000001',
    jsonb_build_array(pg_temp.line(1, 9, 'ONE'))),
  1,
  'up to the ceiling they are taken'
);
reset role;

-- Carol keeps 49 accounts by hand.
insert into public.accounts (owner_space_id, kind, name, currency)
select current_setting('test.c_space')::uuid, 'checking', 'Hand ' || n, 'EUR'
from generate_series(1, private.manual_accounts_max() - 1) n;

set local role authenticated;
select pg_temp.as_user('carol');
select lives_ok(
  $$select public.create_manual_account(
      current_setting('test.c_space')::uuid, 'Last', 'checking', 0)$$,
  'a space holds fifty accounts kept by hand'
);
select throws_ok(
  $$select public.create_manual_account(
      current_setting('test.c_space')::uuid, 'One more', 'checking', 0)$$,
  '22023', 'too many accounts kept by hand',
  'and no more'
);
reset role;

-- ---------------------------------------------------------------------------
-- Phones and pushes
-- ---------------------------------------------------------------------------

set local role authenticated;
select pg_temp.as_user('alice');
select public.register_device('phone-' || lpad(n::text, 2, '0'), 'fr')
from generate_series(1, 12) n;
reset role;

select is(
  (select count(*)::integer from private.devices
   where user_id = '11111111-1111-1111-1111-111111111111'),
  10,
  'a user keeps ten phones'
);
select isnt_empty(
  $$select 1 from private.devices where token = 'phone-12'$$,
  'the one seen last among them'
);

-- More phones than the ceiling, as before it existed.
insert into private.devices (token, user_id, locale)
select 'old-' || n, '22222222-2222-2222-2222-222222222222', 'en'
from generate_series(1, 15) n;

-- Alice shows nothing of her account to Home: Bob may not read its lines.
insert into public.notifications (id, user_id, space_id, kind, payload)
select v.id::uuid, v.user_id::uuid, null, 'large_expense',
  jsonb_build_object('transaction_id', t.id, 'account_id', t.account_id,
    'label', 'ONE', 'amount_cents', t.amount_cents, 'currency', 'EUR',
    'booked_on', t.booked_at)
from (values
  ('d0000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111'),
  ('d0000000-0000-0000-0000-000000000002',
   '22222222-2222-2222-2222-222222222222')
) as v (id, user_id)
cross join public.transactions t
where t.raw_label = 'ONE';
insert into public.notifications (id, user_id, kind, payload)
values ('d0000000-0000-0000-0000-000000000003',
  '22222222-2222-2222-2222-222222222222', 'change_applied', '{}');

select ok(
  not has_function_privilege('authenticated',
    'public.release_notifications(uuid[])', 'execute')
  and not has_function_privilege('anon',
    'public.release_notifications(uuid[])', 'execute')
  and has_function_privilege('service_role',
    'public.release_notifications(uuid[])', 'execute'),
  'only the push run gives notifications back'
);

set local role service_role;
create temporary table claimed as
select id, jsonb_array_length(devices) as phones
from public.claim_notifications();
select results_eq(
  $$select id, phones from pg_temp.claimed order by id$$,
  $$values
    ('d0000000-0000-0000-0000-000000000001'::uuid, 10),
    ('d0000000-0000-0000-0000-000000000002'::uuid, 0),
    ('d0000000-0000-0000-0000-000000000003'::uuid, 10)$$,
  'a push goes to ten phones at most, and to none for a transaction its user may no longer read'
);
select is_empty(
  $$select 1 from public.claim_notifications()$$,
  'what was claimed is not claimed again'
);
select public.release_notifications(
  array['d0000000-0000-0000-0000-000000000003']::uuid[]);
select results_eq(
  $$select id from public.claim_notifications()$$,
  $$values ('d0000000-0000-0000-0000-000000000003'::uuid)$$,
  'unless the run gave it back'
);
reset role;

-- ---------------------------------------------------------------------------
-- Names
-- ---------------------------------------------------------------------------

set local role authenticated;
select pg_temp.as_user('alice');
select throws_ok(
  $$update public.profiles set display_name = repeat('x', 51)
    where id = '11111111-1111-1111-1111-111111111111'$$,
  '23514', null,
  'a name has fifty characters at most'
);
select throws_ok(
  $$update public.profiles set display_name = E'Bank\nCall 0123'
    where id = '11111111-1111-1111-1111-111111111111'$$,
  '23514', null,
  'on one line'
);
select lives_ok(
  $$update public.profiles set display_name = repeat('x', 50)
    where id = '11111111-1111-1111-1111-111111111111'$$,
  'fifty are fine'
);
reset role;

insert into auth.users (id, email, raw_user_meta_data)
values ('55555555-5555-5555-5555-555555555555', 'dan@example.com',
  jsonb_build_object('full_name', E'Dan\t' || repeat('y', 80)));
select is(
  (select display_name from public.profiles
   where id = '55555555-5555-5555-5555-555555555555'),
  'Dan ' || repeat('y', 46),
  'a long name given at sign-in is cut, not refused'
);

-- ---------------------------------------------------------------------------
-- New subscriptions: each space for itself
-- ---------------------------------------------------------------------------

delete from public.notifications;
delete from public.account_imports;
delete from public.transactions;

-- What a sync brings to an account of Alice (1) or of Carol (4).
create function pg_temp.bring(p_account integer, p_label text, p_on date)
returns void
language sql
as $$
  select public.bank_ingest_transactions(
    ('a0000000-0000-0000-0000-00000000000' || p_account)::uuid, null,
    jsonb_build_array(jsonb_build_object(
      'fingerprint', concat_ws('|', p_label, p_on),
      'booked_at', p_on, 'amount_cents', -1349, 'currency', 'EUR',
      'raw_label', p_label, 'status', 'booked')));
$$;

-- A payment in each of the last three months.
create function pg_temp.subscribe(p_account integer, p_label text)
returns void
language sql
as $$
  select pg_temp.bring(p_account, p_label,
    (current_setting('test.m')::date - make_interval(months => n)
      + interval '4 days')::date)
  from unnest('{3,2,1}'::integer[]) n;
$$;

create function pg_temp.told()
returns table (who uuid, label text)
language sql
as $$
  select n.user_id, n.payload ->> 'label' from public.notifications n
  where n.kind = 'new_subscription'
  order by 1, 2;
$$;

select pg_temp.bring(1, 'OUVERTURE',
  (current_setting('test.m')::date - interval '12 months')::date);
select pg_temp.bring(4, 'OUVERTURE',
  (current_setting('test.m')::date - interval '12 months')::date);
select private.notify_subscriptions(current_setting('test.a_space')::uuid);
select private.notify_subscriptions(current_setting('test.c_space')::uuid);
select is_empty(
  $$select * from pg_temp.told()$$, 'two spaces are first learned'
);

select pg_temp.subscribe(1, 'STREAMINGCO');
select private.notify_subscriptions(current_setting('test.a_space')::uuid);
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values ('11111111-1111-1111-1111-111111111111'::uuid, 'STREAMINGCO')$$,
  'Alice is told her new subscription'
);

select pg_temp.subscribe(4, 'STREAMINGCO');
select private.notify_subscriptions(current_setting('test.c_space')::uuid);
select results_eq(
  $$select * from pg_temp.told()$$,
  $$values
    ('11111111-1111-1111-1111-111111111111'::uuid, 'STREAMINGCO'),
    ('44444444-4444-4444-4444-444444444444'::uuid, 'STREAMINGCO')$$,
  'Carol is told hers, whatever the space of Alice knows'
);

update public.transactions t set signature = 'STREAMINGCO WEB'
from public.accounts a
where a.id = t.account_id and t.signature = 'STREAMINGCO'
  and a.owner_space_id = current_setting('test.c_space')::uuid;
delete from public.notifications;
select private.notify_subscriptions(current_setting('test.c_space')::uuid);
select is_empty(
  $$select * from pg_temp.told()$$,
  'a subscription her space knows under another name is still not new'
);

select * from finish();
rollback;
