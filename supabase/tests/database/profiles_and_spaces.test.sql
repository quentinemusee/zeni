-- Access rules for profiles, spaces and space memberships (milestone 1).
begin;

create extension if not exists pgtap with schema extensions;

select plan(27);

-- ---------------------------------------------------------------------------
-- Fixtures: two users signing up through Google.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  (
    '11111111-1111-1111-1111-111111111111',
    'alice@example.com',
    '{"full_name": "Alice Martin", "avatar_url": "https://example.com/a.png"}'
  ),
  (
    '22222222-2222-2222-2222-222222222222',
    'bob@example.com',
    '{}'
  );

-- ---------------------------------------------------------------------------
-- Sign-up trigger
-- ---------------------------------------------------------------------------

select is(
  (select display_name from public.profiles
   where id = '11111111-1111-1111-1111-111111111111'),
  'Alice Martin',
  'profile takes the Google full name'
);

select is(
  (select avatar_url from public.profiles
   where id = '11111111-1111-1111-1111-111111111111'),
  'https://example.com/a.png',
  'profile takes the Google avatar'
);

select is(
  (select display_name from public.profiles
   where id = '22222222-2222-2222-2222-222222222222'),
  'bob',
  'display name falls back to the e-mail local part'
);

select is(
  (select count(*)::int from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'
     and kind = 'personal'
     and name is null),
  1,
  'exactly one unnamed personal space is created'
);

select is(
  (select role::text from public.space_members m
   join public.spaces s on s.id = m.space_id
   where s.personal_owner_id = '11111111-1111-1111-1111-111111111111'
     and m.user_id = '11111111-1111-1111-1111-111111111111'),
  'owner',
  'the user owns their personal space'
);

select is(
  (select count(*)::int from public.space_members m
   join public.spaces s on s.id = m.space_id
   where s.personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  1,
  'the personal space has a single member'
);

select throws_ok(
  $$insert into public.spaces (kind, personal_owner_id)
    values ('personal', '11111111-1111-1111-1111-111111111111')$$,
  '23505',
  null,
  'a user cannot have two personal spaces'
);

select throws_ok(
  $$insert into public.spaces (kind) values ('shared')$$,
  '23514',
  null,
  'a shared space requires a name'
);

-- ---------------------------------------------------------------------------
-- RLS is enabled everywhere
-- ---------------------------------------------------------------------------

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r'),
  'RLS is enabled on every public table'
);

-- ---------------------------------------------------------------------------
-- As Alice
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select results_eq(
  'select id from public.profiles',
  $$values ('11111111-1111-1111-1111-111111111111'::uuid)$$,
  'Alice only sees her own profile'
);

select is(
  (select count(*)::int from public.spaces),
  1,
  'Alice only sees her personal space'
);

select is(
  (select personal_owner_id from public.spaces),
  '11111111-1111-1111-1111-111111111111'::uuid,
  'the visible space is Alice''s'
);

select is(
  (select count(*)::int from public.space_members),
  1,
  'Alice only sees memberships of her spaces'
);

select lives_ok(
  $$update public.profiles set display_name = 'Alice M.', locale = 'fr'
    where id = '11111111-1111-1111-1111-111111111111'$$,
  'Alice can update her editable profile columns'
);

select is(
  (select display_name from public.profiles),
  'Alice M.',
  'the update is applied'
);

-- An update on someone else's row silently matches nothing.
update public.profiles set display_name = 'hacked'
where id = '22222222-2222-2222-2222-222222222222';

select throws_ok(
  $$update public.profiles set id = '22222222-2222-2222-2222-222222222222'
    where id = '11111111-1111-1111-1111-111111111111'$$,
  '42501',
  null,
  'Alice cannot change her profile id'
);

select throws_ok(
  $$update public.profiles set created_at = now()$$,
  '42501',
  null,
  'Alice cannot change non-editable profile columns'
);

select throws_ok(
  $$update public.profiles set locale = 'de'$$,
  '23514',
  null,
  'only supported locales are accepted'
);

select throws_ok(
  $$insert into public.profiles (id) values (gen_random_uuid())$$,
  '42501',
  null,
  'Alice cannot insert profiles'
);

select throws_ok(
  $$delete from public.profiles$$,
  '42501',
  null,
  'Alice cannot delete profiles'
);

select throws_ok(
  $$insert into public.spaces (kind, name) values ('shared', 'Ours')$$,
  '42501',
  null,
  'Alice cannot create spaces directly'
);

select throws_ok(
  $$update public.spaces set combined_view = true$$,
  '42501',
  null,
  'Alice cannot update spaces directly'
);

select throws_ok(
  $$insert into public.space_members (space_id, user_id)
    select id, '11111111-1111-1111-1111-111111111111' from public.spaces$$,
  '42501',
  null,
  'Alice cannot add memberships directly'
);

select throws_ok(
  $$update public.space_members set trust_all = true$$,
  '42501',
  null,
  'Alice cannot change memberships directly'
);

-- ---------------------------------------------------------------------------
-- As an anonymous client
-- ---------------------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select throws_ok(
  'select * from public.profiles',
  '42501',
  null,
  'anonymous clients cannot read profiles'
);

select throws_ok(
  'select * from public.spaces',
  '42501',
  null,
  'anonymous clients cannot read spaces'
);

-- ---------------------------------------------------------------------------
-- Back as the database owner: Bob's profile was not touched.
-- ---------------------------------------------------------------------------

reset role;

select is(
  (select display_name from public.profiles
   where id = '22222222-2222-2222-2222-222222222222'),
  'bob',
  'Alice could not modify Bob''s profile'
);

select * from finish();

rollback;
