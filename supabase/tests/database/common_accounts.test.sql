-- Common accounts: one joint account fed by each member's bank, duplicates
-- skipped (milestone 6).
begin;

create extension if not exists pgtap with schema extensions;

select plan(38);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob both imported their joint account; Carol is not
-- in the space.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com', '{}');

select set_config('test.bob_space',
  (select id::text from public.spaces
   where personal_owner_id = '22222222-2222-2222-2222-222222222222'),
  true);

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('a1000000-0000-0000-0000-000000000000',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Bank', 'FR',
   now() + interval '180 days'),
  ('b1000000-0000-0000-0000-000000000000',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Bank', 'FR',
   now() + interval '180 days'),
  ('b2000000-0000-0000-0000-000000000000',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Bank', 'FR',
   now() + interval '180 days');

set local role service_role;

select set_config('test.joint_a', public.bank_upsert_account(
  'a1000000-0000-0000-0000-000000000000', 'ref-a', 'uid-a', 'Joint',
  'checking', 'FR76 •••• 0185', 'EUR', false,
  'FR76 3000 1007 9412 3456 7890 185')::text, true);
select set_config('test.main_a', public.bank_upsert_account(
  'a1000000-0000-0000-0000-000000000000', 'ref-a2', 'uid-a2', 'Main',
  'checking', null, 'EUR', false, 'FR7630001007941111111111111')::text, true);
select set_config('test.savings_a', public.bank_upsert_account(
  'a1000000-0000-0000-0000-000000000000', 'ref-a3', 'uid-a3', 'Savings',
  'savings', null, 'EUR')::text, true);
select set_config('test.joint_b', public.bank_upsert_account(
  'b1000000-0000-0000-0000-000000000000', 'ref-b', 'uid-b', 'Compte joint',
  'checking', null, 'EUR', false, 'fr7630001007941234567890185')::text, true);
select set_config('test.livret_b', public.bank_upsert_account(
  'b1000000-0000-0000-0000-000000000000', 'ref-b3', 'uid-b3', 'Livret',
  'savings', null, 'EUR')::text, true);
select set_config('test.other_b', public.bank_upsert_account(
  'b1000000-0000-0000-0000-000000000000', 'ref-b4', 'uid-b4', 'Other',
  'checking', null, 'EUR', false, 'FR7630001007942222222222222')::text, true);
-- Bob linked the same joint account a second time.
select set_config('test.again_b', public.bank_upsert_account(
  'b2000000-0000-0000-0000-000000000000', 'ref-b9', 'uid-b9', 'Joint again',
  'checking', null, 'EUR', false, 'FR7630001007941234567890185')::text, true);

select public.bank_ingest_transactions(
  current_setting('test.joint_a')::uuid, null,
  '[{"fingerprint": "a1", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "a2", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "a3", "provider_tx_id": "tx-rent",
     "booked_at": "2026-12-02", "amount_cents": -80000,
     "raw_label": "LOYER", "currency": "EUR", "status": "booked"}]'
);
select public.bank_ingest_transactions(
  current_setting('test.joint_b')::uuid, null,
  '[{"fingerprint": "b1", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "b2", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "b3", "booked_at": "2026-12-01", "amount_cents": -300,
     "raw_label": "CAFE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "b4", "provider_tx_id": "tx-rent",
     "booked_at": "2026-12-02", "amount_cents": -80000,
     "raw_label": "LOYER DECEMBRE", "currency": "EUR", "status": "booked"},
    {"fingerprint": "b5", "booked_at": "2026-11-15", "amount_cents": -5000,
     "raw_label": "OLD", "currency": "EUR", "status": "booked"},
    {"fingerprint": "b6", "booked_at": "2026-12-03", "amount_cents": -100,
     "raw_label": "WAITING", "currency": "EUR", "status": "pending"}]'
);
reset role;

select is(
  (select count(*)::integer from private.account_identities
   where identity = private.account_identity('FR7630001007941234567890185')),
  3,
  'the same IBAN, however written, gives the same identity'
);

select ok(
  not exists (
    select 1 from private.account_identities
    where identity like '%FR76%' or identity like '%3000%'
  ),
  'the IBAN itself is not stored'
);

-- ---------------------------------------------------------------------------
-- Alice and Bob share their joint account
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select set_config('test.shared',
  public.create_shared_space('Home')::text, true);
reset role;
insert into public.space_members (space_id, user_id)
values (current_setting('test.shared')::uuid,
  '22222222-2222-2222-2222-222222222222');
set local role authenticated;

select is(
  public.share_account(current_setting('test.joint_a')::uuid,
    current_setting('test.shared')::uuid),
  current_setting('test.joint_a')::uuid,
  'the first member to share an account brings it as it is'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.share_account(current_setting('test.main_a')::uuid,
    current_setting('test.shared')::uuid)$$,
  '42501', null,
  'only the person who linked an account shares it'
);

select is(
  public.share_account(current_setting('test.joint_b')::uuid,
    current_setting('test.shared')::uuid),
  current_setting('test.joint_a')::uuid,
  'the same account shared by another member joins the common one'
);

select is_empty(
  $$select 1 from public.accounts
    where id = current_setting('test.joint_b')::uuid$$,
  'there is one joint account, not two'
);

select results_eq(
  $$select raw_label, count(*)::integer from public.transactions
    where account_id = current_setting('test.joint_a')::uuid
    group by raw_label order by raw_label$$,
  $$values ('CAFE', 3), ('LOYER', 1), ('OLD', 1)$$,
  'duplicates are dropped, what one side lacked is kept, counted'
);

select results_eq(
  $$select owner_id from public.account_sources
    where account_id = current_setting('test.joint_a')::uuid$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid)$$,
  'Bob''s bank becomes a source of the common account'
);

select throws_ok(
  $$select provider_account_ref from public.account_sources$$,
  '42501', null,
  'members do not read the provider references of a source'
);

select throws_ok(
  $$select public.set_account_visibility(
    current_setting('test.again_b')::uuid,
    current_setting('test.shared')::uuid, 'balance')$$,
  '22023', null,
  'a personal copy of a common account is not shown there twice'
);

reset role;

select is(
  (select fingerprint from public.transactions
   where account_id = current_setting('test.joint_a')::uuid
     and raw_label = 'OLD'),
  encode(sha256(convert_to(
    current_setting('test.joint_a') || '|booked|2026-11-15|-5000|EUR|OLD|0',
    'UTF8')), 'hex'),
  'a moved transaction gets the fingerprint a sync of the account gives'
);

set local role service_role;

select results_eq(
  $$select id, uid from public.bank_connection_accounts(
    'b1000000-0000-0000-0000-000000000000') order by name$$,
  $$values
    (current_setting('test.joint_a')::uuid, 'uid-b'),
    (current_setting('test.livret_b')::uuid, 'uid-b3'),
    (current_setting('test.other_b')::uuid, 'uid-b4')$$,
  'Bob''s bank syncs into the common account'
);

select is(
  public.bank_ingest_transactions(
    current_setting('test.joint_a')::uuid, null,
    format('[{"fingerprint": "%s", "booked_at": "2026-11-15",
       "amount_cents": -5000, "raw_label": "OLD", "currency": "EUR",
       "status": "booked"}]',
      encode(sha256(convert_to(current_setting('test.joint_a')
        || '|booked|2026-11-15|-5000|EUR|OLD|0', 'UTF8')), 'hex'))::jsonb
  ),
  0,
  'a transaction already imported by another member is skipped'
);

select public.bank_upsert_account(
  'b1000000-0000-0000-0000-000000000000', 'ref-b', 'uid-b-new', 'Compte joint',
  'checking', null, 'EUR');

select is(
  (select provider_account_uid from public.account_sources
   where connection_id = 'b1000000-0000-0000-0000-000000000000'),
  'uid-b-new',
  'a new consent refreshes the source, without a new account'
);

reset role;

-- ---------------------------------------------------------------------------
-- Accounts without an IBAN are merged when a member says so
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.share_account(current_setting('test.savings_a')::uuid,
  current_setting('test.shared')::uuid);
select public.share_account(current_setting('test.main_a')::uuid,
  current_setting('test.shared')::uuid);
select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);

select is(
  public.share_account(current_setting('test.livret_b')::uuid,
    current_setting('test.shared')::uuid),
  current_setting('test.livret_b')::uuid,
  'without an IBAN, nothing is merged on its own'
);
select public.share_account(current_setting('test.other_b')::uuid,
  current_setting('test.shared')::uuid);

select throws_ok(
  $$select public.merge_common_account(current_setting('test.other_b')::uuid,
    current_setting('test.main_a')::uuid)$$,
  '22023', null,
  'two different IBANs are never merged'
);

select throws_ok(
  $$select public.merge_common_account(current_setting('test.livret_b')::uuid,
    current_setting('test.joint_a')::uuid)$$,
  '22023', null,
  'an account is not merged into one its bank already feeds'
);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);

select throws_ok(
  $$select public.merge_common_account(current_setting('test.livret_b')::uuid,
    current_setting('test.savings_a')::uuid)$$,
  '42501', null,
  'only the member whose bank feeds it merges an account'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select public.merge_common_account(current_setting('test.livret_b')::uuid,
  current_setting('test.savings_a')::uuid);

select results_eq(
  $$select status::text, payload ->> 'account_name', payload ->> 'into_name'
    from public.space_requests where kind = 'account_merge'$$,
  $$values ('pending', 'Livret', 'Savings')$$,
  'a merge waits for the other member, who reads both names'
);

select isnt_empty(
  $$select 1 from public.accounts
    where id = current_setting('test.livret_b')::uuid$$,
  'nothing is merged before they agree'
);

select public.merge_common_account(current_setting('test.livret_b')::uuid,
  current_setting('test.savings_a')::uuid);

select results_eq(
  $$select status::text, count(*)::integer from public.space_requests
    where kind = 'account_merge' group by status order by status::text$$,
  $$values ('cancelled', 1), ('pending', 1)$$,
  'asked again, the last request replaces the one that waited'
);

-- The account goes back to Bob meanwhile, then is shared again.
select public.unshare_account(current_setting('test.livret_b')::uuid);
select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select lives_ok(
  $$select public.respond_to_request((select id from public.space_requests
     where kind = 'account_merge' and status = 'pending'), true)$$,
  'agreeing to a merge that no longer holds is no failure'
);

select is_empty(
  $$select 1 from public.space_requests
    where kind = 'account_merge' and status <> 'cancelled'$$,
  'it is withdrawn instead'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select set_config('test.livret_b', (
  select a.id::text from public.accounts a
  where a.name = 'Livret'
    and a.owner_space_id = current_setting('test.bob_space')::uuid
), true);
select public.share_account(current_setting('test.livret_b')::uuid,
  current_setting('test.shared')::uuid);
select public.merge_common_account(current_setting('test.livret_b')::uuid,
  current_setting('test.savings_a')::uuid);

select set_config('request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true);
select public.respond_to_request((select id from public.space_requests
   where kind = 'account_merge' and status = 'pending'), true);

select is_empty(
  $$select 1 from public.accounts
    where id = current_setting('test.livret_b')::uuid$$,
  'once they agree, there is one account'
);

select results_eq(
  $$select owner_id from public.account_sources
    where account_id = current_setting('test.savings_a')::uuid$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid)$$,
  'an account without IBAN is merged into the one its member named'
);

select throws_ok(
  $$select public.revert_request((select id from public.space_requests
    where kind = 'account_merge' and status = 'applied'))$$,
  '42501', null,
  'a merge is not undone by who agreed to it'
);

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
select throws_ok(
  $$select public.revert_request((select id from public.space_requests
    where kind = 'account_merge' and status = 'applied'))$$,
  '42501', null,
  'nor by who asked for it'
);

-- ---------------------------------------------------------------------------
-- Stopping to share, unlinking, leaving
-- ---------------------------------------------------------------------------

select public.unshare_account(current_setting('test.joint_a')::uuid);

reset role;

select is(
  (select owner_space_id from public.accounts
   where id = current_setting('test.joint_a')::uuid),
  current_setting('test.shared')::uuid,
  'the common account stays while another member feeds it'
);

select results_eq(
  $$select a.owner_space_id, a.provider_account_uid,
      (select count(*)::integer from public.transactions t
       where t.account_id = a.id)
    from public.accounts a
    where a.connection_id = 'b1000000-0000-0000-0000-000000000000'
      and a.provider_account_ref = 'ref-b'$$,
  $$values (current_setting('test.bob_space')::uuid, 'uid-b-new', 0)$$,
  'Bob''s bank imports it again in his personal space'
);

select is_empty(
  $$select 1 from public.account_sources
    where account_id = current_setting('test.joint_a')::uuid$$,
  'and no longer feeds the common one'
);

-- Bob shares it again, then Alice unlinks her bank.
set local role authenticated;
select public.share_account(
  (select id from public.accounts
   where connection_id = 'b1000000-0000-0000-0000-000000000000'
     and provider_account_ref = 'ref-b'),
  current_setting('test.shared')::uuid);
reset role;

select public.bank_delete_connection('a1000000-0000-0000-0000-000000000000',
  '11111111-1111-1111-1111-111111111111');

select results_eq(
  $$select connection_id, provider_account_uid,
      (select count(*)::integer from public.transactions t
       where t.account_id = a.id)
    from public.accounts a
    where a.id = current_setting('test.joint_a')::uuid$$,
  $$values ('b1000000-0000-0000-0000-000000000000'::uuid, 'uid-b-new', 5)$$,
  'when a bank is unlinked, another member''s bank takes over, history kept'
);

select is(
  (select connection_id from public.accounts
   where id = current_setting('test.savings_a')::uuid),
  'b1000000-0000-0000-0000-000000000000'::uuid,
  'an account merged by hand is handed over the same way'
);

select is_empty(
  $$select 1 from public.accounts
    where id = current_setting('test.main_a')::uuid$$,
  'an account only Alice fed goes with her bank'
);

set local role authenticated;
select public.leave_space(current_setting('test.shared')::uuid);
reset role;

select results_eq(
  $$select owner_space_id,
      (select count(*)::integer from public.transactions t
       where t.account_id = a.id)
    from public.accounts a
    where a.id = current_setting('test.joint_a')::uuid$$,
  $$values (current_setting('test.bob_space')::uuid, 5)$$,
  'the last source takes the account back to its personal space'
);

-- ---------------------------------------------------------------------------
-- Outsiders
-- ---------------------------------------------------------------------------

insert into public.account_sources
  (connection_id, provider_account_ref, account_id, owner_id)
values ('b2000000-0000-0000-0000-000000000000', 'ref-x',
  current_setting('test.joint_a')::uuid,
  '22222222-2222-2222-2222-222222222222');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true);

select is_empty(
  $$select account_id from public.account_sources$$,
  'outsiders see no source'
);

select throws_ok(
  $$select public.unshare_account(current_setting('test.joint_a')::uuid)$$,
  '42501', null,
  'outsiders cannot stop a source'
);

select throws_ok(
  $$select * from private.account_identities$$,
  '42501', null,
  'identities are not reachable'
);

reset role;
set local role anon;

select throws_ok(
  $$select account_id from public.account_sources$$,
  '42501', null,
  'anon reads no source'
);

reset role;

select * from finish();
rollback;
