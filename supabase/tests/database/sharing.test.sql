-- Shared spaces, invitations, visibility, agreements and leaving
-- (milestone 6).
begin;

create extension if not exists pgtap with schema extensions;

select plan(44);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice has two bank accounts; Bob and Carol nothing.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config(
  'test.alice_space',
  (select id::text from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  true
);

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
   currency, balance_cents)
values
  ('a0000000-0000-0000-0000-000000000001',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main', 'EUR',
   100000),
  ('a0000000-0000-0000-0000-000000000002',
   current_setting('test.alice_space')::uuid,
   '33333333-3333-3333-3333-333333333333', 'ref-2', 'checking', 'Joint',
   'EUR', 50000);

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  '[{"fingerprint": "bread", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "BOULANGERIE", "currency": "EUR", "status": "booked"}]'
);
reset role;

-- ---------------------------------------------------------------------------
-- Alice creates a shared space and invites Bob
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select set_config('test.shared',
  public.create_shared_space(' Home ')::text, true);

select results_eq(
  $$select name, kind::text from public.spaces
    where id = current_setting('test.shared')::uuid$$,
  $$values ('Home', 'shared')$$,
  'a shared space is created with its name'
);

select results_eq(
  $$select role::text from public.space_members
    where space_id = current_setting('test.shared')::uuid$$,
  $$values ('owner')$$,
  'its creator is its owner and only member'
);

select isnt_empty(
  $$select 1 from public.categories
    where space_id = current_setting('test.shared')::uuid$$,
  'a shared space has the default categories'
);

select throws_ok(
  $$select public.create_shared_space('  ')$$,
  '22023', null,
  'a shared space needs a name'
);

select throws_ok(
  $$select public.rename_space(current_setting('test.alice_space')::uuid, 'X')$$,
  '22023', null,
  'a personal space has no name'
);

select set_config('test.token',
  public.create_space_invitation(current_setting('test.shared')::uuid), true);

select throws_ok(
  $$select public.create_space_invitation(
    current_setting('test.alice_space')::uuid)$$,
  '42501', null,
  'nobody is invited to a personal space'
);

select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select results_eq(
  $$select space_name, member_count, is_member
    from public.invitation_preview(current_setting('test.token'))$$,
  $$values ('Home', 1, false)$$,
  'the invitation shows the space to the person who opens it'
);

select throws_ok(
  $$select * from public.invitation_preview('unknown')$$,
  'P0002', null,
  'an unknown invitation leads nowhere'
);

select is_empty(
  $$select 1 from public.space_invitations$$,
  'a person who is not a member does not list the invitations'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is(
  public.accept_space_invitation(current_setting('test.token')),
  current_setting('test.shared')::uuid,
  'Bob joins with the invitation'
);

select results_eq(
  $$select display_name <> '', role::text
    from public.space_member_profiles(current_setting('test.shared')::uuid)$$,
  $$values (true, 'owner'), (true, 'member')$$,
  'members see each other'
);

-- ---------------------------------------------------------------------------
-- Visibility of Alice's personal account
-- ---------------------------------------------------------------------------

select is_empty(
  $$select 1 from public.accounts
    where id = 'a0000000-0000-0000-0000-000000000001'$$,
  'a personal account is hidden by default'
);

select is_empty(
  $$select 1 from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000001'$$,
  'and so are its transactions'
);

select throws_ok(
  $$select public.set_account_visibility(
    'a0000000-0000-0000-0000-000000000001',
    current_setting('test.shared')::uuid, 'full')$$,
  '42501', null,
  'only its owner shows a personal account'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.set_account_visibility(
  'a0000000-0000-0000-0000-000000000001',
  current_setting('test.shared')::uuid, 'balance');
select isnt(
  public.set_budget(current_setting('test.alice_space')::uuid, null, 50000),
  null,
  'a personal budget changes at once'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select results_eq(
  $$select name, balance_cents from public.accounts
    where id = 'a0000000-0000-0000-0000-000000000001'$$,
  $$values ('Main', 100000::bigint)$$,
  'with the balance level, Bob sees the account and its balance'
);

select is_empty(
  $$select 1 from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000001'$$,
  'but not its transactions'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.set_account_visibility(
  'a0000000-0000-0000-0000-000000000001',
  current_setting('test.shared')::uuid, 'full');
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select isnt_empty(
  $$select 1 from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000001'$$,
  'with the full level, Bob sees its transactions'
);

select isnt_empty(
  $$select 1 from public.categories
    where space_id = current_setting('test.alice_space')::uuid$$,
  'and the categories that name them'
);

select is_empty(
  $$select 1 from public.spaces
    where id = current_setting('test.alice_space')::uuid
    union all
    select 1 from public.budgets
    where space_id = current_setting('test.alice_space')::uuid$$,
  'but never Alice''s personal space or budgets'
);

select throws_ok(
  $$select public.set_transaction_category(
    (select id from public.transactions where fingerprint = 'bread'),
    (select id from public.categories
     where space_id = current_setting('test.alice_space')::uuid
       and name_key = 'groceries'),
    false)$$,
  '42501', null,
  'a visible transaction is not categorized by another member'
);

select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select is_empty(
  $$select 1 from public.accounts
    where id = 'a0000000-0000-0000-0000-000000000001'
    union all
    select 1 from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000001'$$,
  'someone outside the space sees nothing'
);

-- ---------------------------------------------------------------------------
-- Agreements
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select is(
  public.set_budget(current_setting('test.shared')::uuid, null, 80000),
  null,
  'a shared budget waits for the other members'
);

select results_eq(
  $$select kind::text, status::text from public.space_requests
    where space_id = current_setting('test.shared')::uuid$$,
  $$values ('budget', 'pending')$$,
  'as a pending request'
);

select is_empty(
  $$select 1 from public.budgets
    where space_id = current_setting('test.shared')::uuid$$,
  'nothing changed yet'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select public.respond_to_request(
  (select id from public.space_requests
   where space_id = current_setting('test.shared')::uuid
     and status = 'pending'),
  true
);

create function pg_temp.shared_budget()
returns bigint
language sql
as $$
  select v.amount_cents
  from public.budgets b
  join public.budget_versions v on v.budget_id = b.id
  where b.space_id = current_setting('test.shared')::uuid
  order by v.valid_from desc
  limit 1
$$;

select is(
  pg_temp.shared_budget(), 80000::bigint,
  'once Bob accepts, the budget applies'
);

select public.set_trust_all(current_setting('test.shared')::uuid, true);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select isnt(
  public.set_budget(current_setting('test.shared')::uuid, null, 90000),
  null,
  'when the others trust all, a change applies at once'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select public.revert_request(
  (select id from public.space_requests
   where space_id = current_setting('test.shared')::uuid
     and payload ->> 'amount_cents' = '90000')
);

select is(
  pg_temp.shared_budget(), 80000::bigint,
  'and can be undone from the history'
);

select public.set_trust_all(current_setting('test.shared')::uuid, false);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.set_shared_expense_mode(
  current_setting('test.shared')::uuid, 'ignore');
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.respond_to_request(
  (select id from public.space_requests
   where space_id = current_setting('test.shared')::uuid
     and status = 'pending'),
  false
);

select results_eq(
  $$select s.shared_expense_mode::text, r.status::text
    from public.spaces s
    join public.space_requests r on r.space_id = s.id
    where s.id = current_setting('test.shared')::uuid
      and r.kind = 'expense_mode'$$,
  $$values ('common_balanced', 'rejected')$$,
  'one refusal rejects a request'
);

select throws_ok(
  $$select public.respond_to_request(
    (select id from public.space_requests
     where space_id = current_setting('test.shared')::uuid
       and kind = 'expense_mode'),
    true)$$,
  '42501', null,
  'a decided request takes no more answers'
);

-- ---------------------------------------------------------------------------
-- Combined view
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.set_combined_view(current_setting('test.shared')::uuid, true);
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is(
  (select balance_cents from public.balance_header(
     current_setting('test.shared')::uuid)),
  null,
  'without the combined view, a personal account adds nothing'
);

select public.respond_to_request(
  (select id from public.space_requests
   where space_id = current_setting('test.shared')::uuid
     and status = 'pending'),
  true
);

select is(
  (select balance_cents from public.balance_header(
     current_setting('test.shared')::uuid)),
  100000::bigint,
  'with everyone''s agreement, the visible accounts add up'
);

select public.set_combined_view(current_setting('test.shared')::uuid, false);

select is(
  (select combined_view from public.spaces
   where id = current_setting('test.shared')::uuid),
  false,
  'one member withdraws it for everyone, at once'
);

-- ---------------------------------------------------------------------------
-- Common account
-- ---------------------------------------------------------------------------

select throws_ok(
  $$select public.share_account('a0000000-0000-0000-0000-000000000002',
    current_setting('test.shared')::uuid)$$,
  '42501', null,
  'only the person who linked a bank account shares it'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.share_account('a0000000-0000-0000-0000-000000000002',
  current_setting('test.shared')::uuid);
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select results_eq(
  $$select name from public.accounts
    where id = 'a0000000-0000-0000-0000-000000000002'$$,
  $$values ('Joint')$$,
  'a common account is visible to every member'
);

-- ---------------------------------------------------------------------------
-- Leaving
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.leave_space(current_setting('test.shared')::uuid);

select is_empty(
  $$select 1 from public.spaces
    where id = current_setting('test.shared')::uuid$$,
  'Alice no longer sees the space she left'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is_empty(
  $$select 1 from public.accounts
    where id in ('a0000000-0000-0000-0000-000000000001',
                 'a0000000-0000-0000-0000-000000000002')
    union all
    select 1 from public.transactions
    where account_id = 'a0000000-0000-0000-0000-000000000001'$$,
  'her accounts stop being visible to Bob at once'
);

select results_eq(
  $$select role::text from public.space_members
    where space_id = current_setting('test.shared')::uuid$$,
  $$values ('owner')$$,
  'Bob, the member left, becomes the owner'
);

reset role;

select is(
  (select owner_space_id from public.accounts
   where id = 'a0000000-0000-0000-0000-000000000002'),
  current_setting('test.alice_space')::uuid,
  'her bank account goes back to her personal space'
);

select is_empty(
  $$select 1 from public.account_visibilities$$,
  'and her visibility settings go'
);

-- An expired invitation leads nowhere.
update public.space_invitations set expires_at = now() - interval '1 day';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.accept_space_invitation(current_setting('test.token'))$$,
  'P0002', null,
  'an expired invitation is refused'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.leave_space(current_setting('test.shared')::uuid);

reset role;

select is_empty(
  $$select 1 from public.spaces
    where id = current_setting('test.shared')::uuid$$,
  'the last member out deletes the space'
);

-- ---------------------------------------------------------------------------
-- Anonymous users get nothing
-- ---------------------------------------------------------------------------

set local role anon;

select throws_ok(
  $$select public.create_shared_space('Anon')$$,
  '42501', null,
  'anon creates no space'
);

select throws_ok(
  $$select 1 from public.space_requests$$,
  '42501', null,
  'anon reads no request'
);

select * from finish();
rollback;
