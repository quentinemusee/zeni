-- A password given before the address was confirmed never opens the account.
begin;

create extension if not exists pgtap with schema extensions;

select plan(13);

insert into auth.users (id, email, encrypted_password, email_confirmed_at)
values
  ('11111111-1111-1111-1111-111111111111', 'signup@example.com', 'planted', null),
  ('22222222-2222-2222-2222-222222222222', 'recovery@example.com', 'planted', null),
  ('33333333-3333-3333-3333-333333333333', 'both@example.com', 'planted', null),
  ('44444444-4444-4444-4444-444444444444', 'waiting@example.com', 'planted', null),
  ('55555555-5555-5555-5555-555555555555', 'google@example.com', null, now());

create function pg_temp.password_of(p_email text) returns text
language sql as $$
  select encrypted_password from auth.users where email = p_email
$$;

-- What the link of a sign-up does.
update auth.users set email_confirmed_at = now()
where email = 'signup@example.com';
select is(pg_temp.password_of('signup@example.com'), null,
  'confirming the address forgets the password given before');

-- What the link of a forgotten password does to an address never confirmed.
update auth.users set last_sign_in_at = now(), email_confirmed_at = now()
where email = 'recovery@example.com';
select is(pg_temp.password_of('recovery@example.com'), null,
  'so does a link to a new password');

update auth.users
set email_confirmed_at = now(), encrypted_password = 'planted again'
where email = 'both@example.com';
select is(pg_temp.password_of('both@example.com'), null,
  'a password that comes with the confirmation is forgotten too');

update auth.users set updated_at = now() where email = 'waiting@example.com';
select is(pg_temp.password_of('waiting@example.com'), 'planted',
  'nothing changes while the address waits');

-- Once confirmed, the password belongs to the owner of the address.
update auth.users set encrypted_password = 'chosen'
where email = 'signup@example.com';
select is(pg_temp.password_of('signup@example.com'), 'chosen',
  'a password chosen after the confirmation is kept');

update auth.users set last_sign_in_at = now(), updated_at = now()
where email = 'signup@example.com';
select is(pg_temp.password_of('signup@example.com'), 'chosen',
  'signing in keeps it');

update auth.users
set email = 'moved@example.com', email_confirmed_at = now() + interval '1 day'
where email = 'signup@example.com';
select is(pg_temp.password_of('moved@example.com'), 'chosen',
  'changing the address keeps it');

update auth.users set last_sign_in_at = now(), encrypted_password = 'added'
where email = 'google@example.com';
select is(pg_temp.password_of('google@example.com'), 'added',
  'a Google account, confirmed from the start, may be given a password');

select throws_ok(
  $$update auth.users set email_change = 'victim@example.com'
    where email = 'google@example.com'$$,
  '42501', null, 'an account cannot ask for another address');
select lives_ok(
  $$update auth.users set email_change = '', updated_at = now()
    where email = 'google@example.com'$$,
  'clearing the request is allowed');
select lives_ok(
  $$update auth.users set email_change = 'x', deleted_at = now()
    where email = 'waiting@example.com'$$,
  'so is deleting a user the soft way');

select ok(
  not exists (
    select 1 from unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, f, 'execute')
  ),
  'no client can call ' || f
)
from unnest(array[
  'private.forget_unproven_password()',
  'private.refuse_email_change()'
]) f;

select * from finish();
rollback;
