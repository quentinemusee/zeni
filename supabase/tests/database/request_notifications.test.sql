-- Who is asked and who is told of the changes in a shared space
-- (milestone 8).
begin;

create extension if not exists pgtap with schema extensions;

select plan(29);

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

create function pg_temp.answer(p_name text, p_accept boolean)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    'select public.respond_to_request(%L, %L)', r.id, p_accept))
  from public.space_requests r where r.status = 'pending';
$$;

create function pg_temp.inbox()
returns table (who text, kind text, unread boolean, amount text)
language sql
as $$
  select split_part(u.email, '@', 1), n.kind::text, n.read_at is null,
    r.payload ->> 'amount_cents'
  from public.notifications n
  join auth.users u on u.id = n.user_id
  join public.space_requests r on r.id = n.request_id
  order by 1, 2, 4;
$$;

create function pg_temp.pushes()
returns bigint
language sql
as $$
  with requested as (
    delete from net.http_request_queue
    where url = 'https://project.test/functions/v1/notify'
    returning 1
  )
  select count(*) from requested;
$$;

-- ---------------------------------------------------------------------------
-- Asked, then told
-- ---------------------------------------------------------------------------

select pg_temp.ask('alice', 100);
select results_eq(
  $$select n.user_id, n.space_id, n.kind, n.payload
    from public.notifications n$$,
  $$select '22222222-2222-2222-2222-222222222222'::uuid,
      '50000000-0000-0000-0000-000000000001'::uuid,
      'change_request'::public.notification_kind,
      jsonb_build_object('request_id', r.id, 'request_kind', 'budget',
        'author_name', 'Alice')
    from public.space_requests r$$,
  'who has to answer is asked, neither the author nor who trusts all'
);
select is(pg_temp.pushes(), 1::bigint, 'the request is pushed at once');

select pg_temp.answer('bob', true);
select results_eq(
  $$select n.user_id, n.space_id, n.kind, n.payload
    from public.notifications n$$,
  $$select '55555555-5555-5555-5555-555555555555'::uuid,
      '50000000-0000-0000-0000-000000000001'::uuid,
      'change_applied'::public.notification_kind,
      jsonb_build_object('request_id', r.id, 'request_kind', 'budget',
        'author_name', 'Alice')
    from public.space_requests r$$,
  'once applied, who trusts all is told; who accepted has nothing left to do'
);
select is(pg_temp.pushes(), 1::bigint, 'the change is pushed at once');

select pg_temp.as_user('dan', format('select public.revert_request(%L)', id))
from public.space_requests;
select results_eq(
  $$select i.who, i.kind, n.payload ->> 'author_name'
    from pg_temp.inbox() i
    join auth.users u on u.email = i.who || '@example.com'
    join public.notifications n on n.user_id = u.id$$,
  $$values ('alice', 'change_applied', 'Dan'),
    ('bob', 'change_applied', 'Dan')$$,
  'a reverted change is no longer told to who undid it, and is to the others'
);
select is(pg_temp.pushes(), 1::bigint, 'and it is pushed at once');
delete from public.notifications;

select pg_temp.ask('alice', 110);
select pg_temp.answer('bob', true);
select pg_temp.ask('alice', 120);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '120'),
    ('dan', 'change_applied', true, '110')$$,
  'a new request leaves the changes already told alone'
);
select pg_temp.as_user('dan', 'select public.mark_notifications_read(now())');
select pg_temp.as_user('dan', format('select public.revert_request(%L)', id))
from public.space_requests where payload ->> 'amount_cents' = '110';
select pg_temp.answer('bob', false);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('alice', 'change_applied', true, '110'),
    ('bob', 'change_applied', true, '110'),
    ('dan', 'change_applied', false, '110')$$,
  'what was read stays in the inbox'
);
delete from public.notifications;

-- ---------------------------------------------------------------------------
-- Requests that end otherwise
-- ---------------------------------------------------------------------------

update public.space_members set trust_all = false;
select pg_temp.ask('alice', 200);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '200'),
    ('dan', 'change_request', true, '200')$$,
  'every member is asked when nobody trusts all'
);
select pg_temp.answer('bob', false);
select is_empty(
  $$select * from pg_temp.inbox()$$,
  'a refusal ends the request for the others too'
);

select pg_temp.ask('alice', 300);
select pg_temp.as_user('dan', 'select public.mark_notifications_read(now())');
select pg_temp.as_user('alice',
  format('select public.cancel_request(%L)', id))
from public.space_requests where status = 'pending';
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('dan', 'change_request', false, '300')$$,
  'a cancelled request leaves no unread notification'
);
delete from public.notifications;

select pg_temp.as_user('alice',
  $$select public.set_combined_view('50000000-0000-0000-0000-000000000001',
    true)$$);
select is(
  (select count(*) from public.notifications
   where kind = 'change_request' and payload ->> 'request_kind' = 'combined_view'),
  2::bigint,
  'the combined view asks everyone'
);
select pg_temp.as_user('bob',
  $$select public.set_combined_view('50000000-0000-0000-0000-000000000001',
    false)$$);
select is_empty(
  $$select * from pg_temp.inbox()$$,
  'withdrawing it cancels the question'
);

-- ---------------------------------------------------------------------------
-- Members who come, trust, or stop trusting
-- ---------------------------------------------------------------------------

select pg_temp.ask('alice', 400);
select pg_temp.answer('dan', true);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '400')$$,
  'who answered has nothing left to do'
);
insert into public.space_members (space_id, user_id, role)
values ('50000000-0000-0000-0000-000000000001',
  '44444444-4444-4444-4444-444444444444', 'member');
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '400'),
    ('carol', 'change_request', true, '400')$$,
  'a new member is asked what the space still waits for'
);
select pg_temp.as_user('carol',
  $$select public.set_trust_all('50000000-0000-0000-0000-000000000001',
    true)$$);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '400')$$,
  'who starts to trust all has nothing left to answer'
);
select pg_temp.as_user('carol',
  $$select public.set_trust_all('50000000-0000-0000-0000-000000000001',
    false)$$);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('bob', 'change_request', true, '400'),
    ('carol', 'change_request', true, '400')$$,
  'who stops is asked again'
);
select pg_temp.answer('bob', true);
update public.space_members set trust_all = true
where user_id = '55555555-5555-5555-5555-555555555555';
select pg_temp.as_user('carol',
  $$select public.set_trust_all('50000000-0000-0000-0000-000000000001',
    true)$$);
select results_eq(
  $$select status::text from public.space_requests
    where payload ->> 'amount_cents' = '400'$$,
  $$values ('applied')$$,
  'trusting all settles the requests that only waited for it'
);
select is_empty(
  $$select * from pg_temp.inbox()$$,
  'neither who settled a request nor who had accepted it is told'
);

update public.space_members set trust_all = true;
select pg_temp.pushes();
select pg_temp.ask('bob', 500);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('alice', 'change_applied', true, '500'),
    ('carol', 'change_applied', true, '500'),
    ('dan', 'change_applied', true, '500')$$,
  'a change nobody had to accept is told to all the others'
);
select is(pg_temp.pushes(), 1::bigint, 'in one push');
delete from public.notifications;

-- Leaving a space answers nothing in the others' name.
update public.space_members set trust_all = false
where user_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.ask('alice', 600);
select pg_temp.as_user('bob',
  $$select public.leave_space('50000000-0000-0000-0000-000000000001')$$);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('carol', 'change_applied', true, '600'),
    ('dan', 'change_applied', true, '600')$$,
  'a request that waited for who left applies and is told'
);
delete from public.notifications;

-- An author who leaves loses their answer, not their request.
update public.space_members set trust_all = false
where user_id = '55555555-5555-5555-5555-555555555555';
select pg_temp.ask('alice', 650);
select pg_temp.as_user('alice',
  $$select public.leave_space('50000000-0000-0000-0000-000000000001')$$);
insert into public.space_members (space_id, user_id, role)
values ('50000000-0000-0000-0000-000000000001',
  '11111111-1111-1111-1111-111111111111', 'member');
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('dan', 'change_request', true, '650')$$,
  'an author who comes back is not asked their own request'
);
select pg_temp.answer('dan', true);
select results_eq(
  $$select * from pg_temp.inbox()$$,
  $$values ('carol', 'change_applied', true, '650')$$,
  'nor told of their own change'
);
update public.space_members set trust_all = true
where user_id = '55555555-5555-5555-5555-555555555555';
delete from public.notifications;

-- ---------------------------------------------------------------------------
-- Settings and names
-- ---------------------------------------------------------------------------

update public.notification_settings set applied_changes = false
where user_id = '55555555-5555-5555-5555-555555555555';
update public.notification_settings set change_requests = false
where user_id = '44444444-4444-4444-4444-444444444444';
update public.space_members set trust_all = false
where user_id = '44444444-4444-4444-4444-444444444444';
select pg_temp.ask('alice', 700);
select is_empty(
  $$select * from pg_temp.inbox()$$,
  'who turned the requests off is not asked'
);
select pg_temp.answer('carol', true);
select is_empty(
  $$select * from pg_temp.inbox()$$,
  'who turned the changes off is not told'
);

update public.notification_settings
set applied_changes = true, change_requests = true;
update public.profiles set display_name = ' ';
select pg_temp.ask('alice', 800);
select results_eq(
  $$select payload -> 'author_name' from public.notifications$$,
  $$values ('null'::jsonb)$$,
  'an author without a name stays unnamed'
);

-- A push that cannot leave.
delete from vault.secrets;
delete from public.notifications;
select lives_ok(
  $$select pg_temp.ask('alice', 900)$$,
  'a push that cannot leave stops no change'
);
select isnt_empty(
  $$select * from pg_temp.inbox()$$,
  'the inbox has it'
);

select * from finish();
rollback;
