-- A member who sends many requests rings the phone of the others ten times an
-- hour at most, and hides nothing from them.
begin;

create extension if not exists pgtap with schema extensions;

select plan(8);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice, Bob and Dan share "Home"; Dan trusts all. Carol is
-- outside.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
   '{"full_name": "Alice"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob"}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com',
   '{"full_name": "Carol"}'),
  ('55555555-5555-5555-5555-555555555555', 'dan@example.com',
   '{"full_name": "Dan"}');

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role, trust_all, joined_at)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner', false,
   now() - interval '3 days'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member', false,
   now() - interval '2 days'),
  ('50000000-0000-0000-0000-000000000001',
   '55555555-5555-5555-5555-555555555555', 'member', true,
   now() - interval '1 day');

select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');

-- Runs a statement as a user of the app.
create function pg_temp.as_user(p_name text, p_sql text)
returns void
language plpgsql
as $$
declare
  user_id uuid := (select u.id from auth.users u
                   where u.email = p_name || '@example.com');
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', user_id, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  reset role;
end;
$$;

-- A budget of p_amount for the whole month of Home, asked by p_name.
create function pg_temp.ask(p_name text, p_amount bigint)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    $q$select public.set_budget('50000000-0000-0000-0000-000000000001', null, %s)$q$,
    p_amount));
$$;

-- p_name asks and takes back p_times requests.
create function pg_temp.flood(p_name text, p_times integer)
returns void
language plpgsql
as $$
begin
  for i in 1..p_times loop
    perform pg_temp.ask(p_name, 100000 + i);
    perform pg_temp.as_user(p_name, format(
      'select public.cancel_request(%L)',
      (select r.id from public.space_requests r where r.status = 'pending')));
  end loop;
end;
$$;

create function pg_temp.rings()
returns bigint
language sql
as $$ select count(*) from net.http_request_queue $$;

select pg_temp.flood('alice', 9);
select pg_temp.ask('alice', 200000);
select is(pg_temp.rings(), 10::bigint, 'ten requests in an hour are pushed');
select is(
  (select count(*) from public.claim_notifications()
   where kind = 'change_request'),
  1::bigint,
  'what is taken back meanwhile is not sent'
);

select pg_temp.as_user('alice', format('select public.cancel_request(%L)',
  (select r.id from public.space_requests r where r.status = 'pending')));
select pg_temp.ask('alice', 300000);
select is(pg_temp.rings(), 10::bigint, 'the next one does not ring');
select is(
  (select count(*) from public.claim_notifications()
   where kind = 'change_request'),
  0::bigint,
  'nor leaves with the push of another'
);
select pg_temp.as_user('bob', $$
  create temporary table inbox on commit drop as
  select n.payload ->> 'author_name' as author, n.read_at
  from public.notifications n where n.kind = 'change_request'$$);
select results_eq(
  'select * from pg_temp.inbox',
  $$values ('Alice', null::timestamptz)$$,
  'but waits in the app like the others'
);

-- The limit is between two people.
select pg_temp.as_user('alice', format('select public.cancel_request(%L)',
  (select r.id from public.space_requests r where r.status = 'pending')));
select pg_temp.ask('bob', 400000);
select is(pg_temp.rings(), 11::bigint, 'another member still rings');

select pg_temp.as_user('bob', format('select public.cancel_request(%L)',
  (select r.id from public.space_requests r where r.status = 'pending')));
update private.request_push_counts set since = since - interval '61 minutes';
select pg_temp.ask('alice', 500000);
select is(pg_temp.rings(), 12::bigint, 'and an hour later so does the first');

select ok(
  not has_table_privilege('authenticated', 'private.request_push_counts',
    'select, insert, update, delete')
  and (select c.relrowsecurity from pg_class c
       where c.oid = 'private.request_push_counts'::regclass),
  'no user reads who rang whom'
);

select * from finish();
rollback;
