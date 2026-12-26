-- Leaving a space that waits for the leaver, or that nobody is left in
-- (milestone 8). The common accounts are in common_accounts.test.sql.
begin;

create extension if not exists pgtap with schema extensions;

select plan(11);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice, Bob and Carol share "Home". Bob owns it; Carol joined
-- before Alice.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com');

insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role, joined_at)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'member', now()),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'owner',
   now() - interval '2 days'),
  ('50000000-0000-0000-0000-000000000001',
   '44444444-4444-4444-4444-444444444444', 'member',
   now() - interval '1 day');
insert into public.categories (id, space_id, name)
values ('c0000000-0000-0000-0000-000000000001',
  '50000000-0000-0000-0000-000000000001', 'Garden');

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

-- An expense of p_cents of a member, shared with Home.
create function pg_temp.share(p_name text, p_label text, p_cents bigint)
returns void
language plpgsql
as $$
declare
  user_id uuid := (select u.id from auth.users u
                   where u.email = p_name || '@example.com');
  connection uuid;
  account uuid;
  transaction uuid;
begin
  insert into public.bank_connections (owner_id, provider, institution_name,
    institution_country, consent_expires_at, status)
  values (user_id, 'enable_banking', 'Test Bank', 'FR',
    now() + interval '90 days', 'active')
  returning id into connection;
  insert into public.accounts (owner_space_id, connection_id,
    provider_account_ref, kind, name, institution_name, currency)
  select s.id, connection, p_label, 'checking', 'Main', 'Test Bank', 'EUR'
  from public.spaces s where s.personal_owner_id = user_id
  returning id into account;
  insert into public.transactions (account_id, fingerprint, booked_at,
    amount_cents, currency, raw_label, status)
  values (account, p_label, current_date, p_cents, 'EUR', p_label, 'booked')
  returning id into transaction;
  perform private.refresh_account_transactions(account);
  perform pg_temp.as_user(p_name, format(
    $q$select public.share_expense(%L, '50000000-0000-0000-0000-000000000001')$q$,
    transaction));
end;
$$;

-- Accepts the budget request of p_amount.
create function pg_temp.accept(p_name text, p_amount bigint)
returns void
language sql
as $$
  select pg_temp.as_user(p_name,
    format('select public.respond_to_request(%L, true)', r.id))
  from public.space_requests r
  where (r.payload ->> 'amount_cents')::bigint = p_amount;
$$;

select pg_temp.share('alice', 'BAKERY', -4000);
select pg_temp.share('bob', 'MARKET', -2500);

-- ---------------------------------------------------------------------------
-- Bob leaves: 400 is applied, 500 and 10 wait for him, 600 for Carol
-- ---------------------------------------------------------------------------

select pg_temp.as_user('alice', format(
  $$select public.set_budget('50000000-0000-0000-0000-000000000001', %L, %s)$$,
  x.category, x.amount))
from (values
  (null, 40000),
  (null, 50000),
  ('c0000000-0000-0000-0000-000000000001', 1000),
  (null, 60000)
) as x (category, amount);
select pg_temp.accept('bob', 40000);
select pg_temp.accept('carol', 40000);
select pg_temp.accept('carol', 50000);
select pg_temp.accept('carol', 1000);
select pg_temp.accept('bob', 60000);
delete from public.categories
where id = 'c0000000-0000-0000-0000-000000000001';

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
set local role authenticated;

select lives_ok(
  $$select public.leave_space('50000000-0000-0000-0000-000000000001')$$,
  'a request that waits for them does not keep a member in'
);
select is(
  (select auth.uid()),
  '22222222-2222-2222-2222-222222222222'::uuid,
  'the caller is still themselves'
);
select throws_ok(
  $$select public.leave_space('50000000-0000-0000-0000-000000000001')$$,
  '42501', 'space not found',
  'nobody leaves twice'
);

reset role;

select results_eq(
  $$select payload ->> 'amount_cents', status::text
    from public.space_requests order by 1$$,
  $$values ('1000', 'cancelled'), ('40000', 'applied'), ('50000', 'applied'),
    ('60000', 'pending')$$,
  'what only waited for them applies; what no longer can is cancelled'
);
select is(
  (select v.amount_cents from public.budgets b
   join public.budget_versions v on v.budget_id = b.id
   where b.space_id = '50000000-0000-0000-0000-000000000001'),
  50000::bigint,
  'the budget changed'
);
select results_eq(
  $$select r.payload ->> 'amount_cents'
    from public.space_request_votes v
    join public.space_requests r on r.id = v.request_id
    where v.user_id = '22222222-2222-2222-2222-222222222222'$$,
  $$values ('40000')$$,
  'their answers stay on what is decided, not on what still waits'
);
select results_eq(
  $$select user_id, role::text from public.space_members
    where space_id = '50000000-0000-0000-0000-000000000001' order by 1$$,
  $$values
    ('11111111-1111-1111-1111-111111111111'::uuid, 'member'),
    ('44444444-4444-4444-4444-444444444444', 'owner')$$,
  'the space goes to who joined first'
);
select is(
  (select count(*) from public.shared_expenses), 2::bigint,
  'the expenses stay shared while somebody is left'
);

-- ---------------------------------------------------------------------------
-- The others leave too: the space goes
-- ---------------------------------------------------------------------------

select pg_temp.as_user(x.name,
  $$select public.leave_space('50000000-0000-0000-0000-000000000001')$$)
from (values ('alice'), ('carol')) as x (name);

select is_empty(
  $$select 1 from public.spaces where kind = 'shared'$$,
  'the last to leave closes the space'
);
select is_empty(
  $$select 1 from public.shared_expenses$$,
  'nothing is shared any more'
);
select results_eq(
  $$select t.raw_label, p.amount_cents, s.personal_owner_id
    from public.transactions t
    join public.transaction_splits p on p.transaction_id = t.id
    join public.spaces s on s.id = p.space_id
    order by 1$$,
  $$values
    ('BAKERY', -4000::bigint, '11111111-1111-1111-1111-111111111111'::uuid),
    ('MARKET', -2500, '22222222-2222-2222-2222-222222222222')$$,
  'every expense returns whole to its payer'
);

select * from finish();
rollback;
