-- Access rules and server RPCs for bank connections, accounts and
-- transactions (milestone 2).
begin;

create extension if not exists pgtap with schema extensions;

select plan(69);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice links a bank, Bob has nothing.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}');

select set_config(
  'test.alice_space',
  (select id::text from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  true
);
select set_config(
  'test.bob_space',
  (select id::text from public.spaces
   where personal_owner_id = '22222222-2222-2222-2222-222222222222'),
  true
);

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'private') and c.relkind = 'r'),
  'RLS is enabled on every public and private table'
);

-- ---------------------------------------------------------------------------
-- Server RPCs, as the Edge Functions (service_role)
-- ---------------------------------------------------------------------------

set local role service_role;

select set_config(
  'test.state',
  public.bank_create_auth_request(
    '11111111-1111-1111-1111-111111111111', 'Mock Bank', 'FR'
  )::text,
  true
);

select throws_ok(
  $$select * from public.bank_consume_auth_request(
    current_setting('test.state')::uuid,
    '22222222-2222-2222-2222-222222222222')$$,
  '42501',
  null,
  'a consent state cannot be consumed by another user'
);

select results_eq(
  $$select connection_id, institution_name, institution_country
    from public.bank_consume_auth_request(
      current_setting('test.state')::uuid,
      '11111111-1111-1111-1111-111111111111')$$,
  $$values (null::uuid, 'Mock Bank', 'FR')$$,
  'the user who started the flow consumes the state'
);

select throws_ok(
  $$select * from public.bank_consume_auth_request(
    current_setting('test.state')::uuid,
    '11111111-1111-1111-1111-111111111111')$$,
  '42501',
  null,
  'a consent state is valid only once'
);

select set_config(
  'test.connection',
  public.bank_save_connection(
    '11111111-1111-1111-1111-111111111111', null, 'enable_banking',
    'session-1', 'Mock Bank', 'FR', now() + interval '180 days'
  )::text,
  true
);

select is(
  public.bank_session_id(current_setting('test.connection')::uuid),
  'session-1',
  'the session id is stored in Vault and read back'
);

select ok(
  not exists (
    select 1 from public.bank_connections where provider = 'session-1'
      or institution_name = 'session-1'
  ),
  'the session id is not stored in a public table'
);

select throws_ok(
  $$select public.bank_create_auth_request(
    '22222222-2222-2222-2222-222222222222', 'Mock Bank', 'FR',
    current_setting('test.connection')::uuid)$$,
  '42501',
  null,
  'nobody can reconnect someone else''s connection'
);

select is(
  public.bank_save_connection(
    '11111111-1111-1111-1111-111111111111',
    current_setting('test.connection')::uuid, 'enable_banking',
    'session-2', 'Mock Bank', 'FR', now() + interval '90 days'
  ),
  current_setting('test.connection')::uuid,
  'a reconnection renews the same connection'
);

select is(
  public.bank_session_id(current_setting('test.connection')::uuid),
  'session-2',
  'a reconnection replaces the session id'
);

select throws_ok(
  $$select public.bank_save_connection(
    '22222222-2222-2222-2222-222222222222',
    current_setting('test.connection')::uuid, 'enable_banking',
    'session-x', 'Mock Bank', 'FR', now())$$,
  '42501',
  null,
  'a connection cannot be renewed for another owner'
);

select set_config(
  'test.account',
  public.bank_upsert_account(
    current_setting('test.connection')::uuid, 'ref-1', 'uid-1',
    'Compte courant', 'checking', 'FR76…1234', 'EUR'
  )::text,
  true
);

select is(
  (select owner_space_id from public.accounts
   where id = current_setting('test.account')::uuid),
  current_setting('test.alice_space')::uuid,
  'a synced account goes to its owner''s personal space'
);

select is(
  (select institution_name from public.accounts
   where id = current_setting('test.account')::uuid),
  'Mock Bank',
  'a synced account carries its bank name'
);

-- The user renames nothing yet, but changes the kind.
update public.accounts set kind = 'savings'
where id = current_setting('test.account')::uuid;

select is(
  public.bank_upsert_account(
    current_setting('test.connection')::uuid, 'ref-1', 'uid-2',
    'Other name', 'checking', 'FR76…1234', 'EUR'
  ),
  current_setting('test.account')::uuid,
  'the same bank account is matched by its stable reference'
);

select results_eq(
  $$select name, kind::text, provider_account_uid from public.accounts
    where id = current_setting('test.account')::uuid$$,
  $$values ('Compte courant', 'savings', 'uid-2')$$,
  'a refresh keeps the name and kind and updates the session id'
);

update public.accounts set kind = 'checking'
where id = current_setting('test.account')::uuid;

select lives_ok(
  $$select public.bank_set_account_balance(
    current_setting('test.account')::uuid, 123456, 'CLBD', now())$$,
  'the balance of a synced account is recorded'
);

update public.accounts set currency = 'XXX'
where id = current_setting('test.account')::uuid;

select public.bank_set_account_balance(
  current_setting('test.account')::uuid, 123456, 'CLBD', now(), 'XXX');

select is(
  (select currency from public.accounts
   where id = current_setting('test.account')::uuid),
  'XXX',
  'an unknown balance currency leaves the account currency alone'
);

select public.bank_set_account_balance(
  current_setting('test.account')::uuid, 123456, 'CLBD', now(), 'EUR', 130000);

select is(
  (select currency from public.accounts
   where id = current_setting('test.account')::uuid),
  'EUR',
  'a known balance currency corrects the account currency'
);

select is(
  (select expected_balance_cents from public.accounts
   where id = current_setting('test.account')::uuid),
  130000::bigint,
  'the expected balance is recorded next to the booked one'
);

select set_config('test.card', public.bank_upsert_account(
  current_setting('test.connection')::uuid, 'ref-card', 'uid-card',
  'Carte bancaire', 'checking', null, 'EUR', true
)::text, true);

select public.bank_set_account_balance(
  current_setting('test.card')::uuid, -45000, 'OTHR', now(), 'EUR');

select ok(
  (select is_card from public.accounts
   where id = current_setting('test.card')::uuid),
  'a payment card exposed as an account is flagged as a card'
);

select set_config('test.nocurrency', public.bank_upsert_account(
  current_setting('test.connection')::uuid, 'ref-nocur', 'uid-nocur',
  'Sans devise', 'checking', null, null
)::text, true);

select is(
  (select currency from public.accounts
   where id = current_setting('test.nocurrency')::uuid),
  null,
  'a bank account without currency keeps it unknown'
);

select public.bank_set_account_currency(
  current_setting('test.nocurrency')::uuid, 'EUR');

select is(
  (select currency from public.accounts
   where id = current_setting('test.nocurrency')::uuid),
  'EUR',
  'the currency learnt from the transactions is recorded'
);

select public.bank_upsert_account(
  current_setting('test.connection')::uuid, 'ref-nocur', 'uid-nocur',
  'Sans devise', 'checking', null, null);

select is(
  (select currency from public.accounts
   where id = current_setting('test.nocurrency')::uuid),
  'EUR',
  'a refresh without currency keeps the known one'
);

delete from public.accounts
where id = current_setting('test.nocurrency')::uuid;

select throws_ok(
  $$insert into public.accounts (owner_space_id, kind, name, balance_cents)
    values (current_setting('test.alice_space')::uuid, 'savings', 'X', 0)$$,
  '23514',
  'new row for relation "accounts" violates check constraint "accounts_currency_known_for_manual"',
  'a manual account needs a currency'
);

select is(
  public.bank_ingest_transactions(
    current_setting('test.account')::uuid,
    null,
    $$[
      {"provider_tx_id": "tx-1", "fingerprint": "f1", "booked_at": "2026-12-01",
       "amount_cents": -1250, "currency": "EUR", "raw_label": "CB CAFE",
       "status": "booked"},
      {"provider_tx_id": null, "fingerprint": "f2", "booked_at": "2026-12-02",
       "amount_cents": 250000, "currency": "EUR", "raw_label": "SALAIRE",
       "status": "booked"},
      {"provider_tx_id": null, "fingerprint": "p1", "booked_at": "2026-12-10",
       "amount_cents": -4200, "currency": "EUR", "raw_label": "CB SUPERMARCHE",
       "status": "pending"}
    ]$$::jsonb
  ),
  3,
  'transactions are ingested'
);

select is(
  public.bank_ingest_transactions(
    current_setting('test.account')::uuid,
    '2026-12-01',
    $$[
      {"provider_tx_id": "tx-1", "fingerprint": "f1-changed",
       "booked_at": "2026-12-01", "amount_cents": -1250, "currency": "EUR",
       "raw_label": "CB CAFE PARIS", "status": "booked"},
      {"provider_tx_id": null, "fingerprint": "f2", "booked_at": "2026-12-02",
       "amount_cents": 250000, "currency": "EUR", "raw_label": "SALAIRE",
       "status": "booked"},
      {"provider_tx_id": "tx-3", "fingerprint": "b1", "booked_at": "2026-12-11",
       "amount_cents": -4200, "currency": "EUR", "raw_label": "CB SUPERMARCHE",
       "status": "booked"}
    ]$$::jsonb
  ),
  1,
  'duplicates are skipped by bank id, then by fingerprint'
);

select results_eq(
  $$select fingerprint, status::text from public.transactions
    where account_id = current_setting('test.account')::uuid
    order by booked_at$$,
  $$values ('f1', 'booked'), ('f2', 'booked'), ('b1', 'booked')$$,
  'the pending transaction is replaced by its booked version'
);

select is(
  public.bank_ingest_transactions(
    current_setting('test.account')::uuid,
    '2026-12-01',
    $$[
      {"provider_tx_id": "tx-1", "fingerprint": "f1", "booked_at": "2026-12-01",
       "amount_cents": -1250, "currency": "EUR", "raw_label": "CB CAFE",
       "status": "booked", "merchant_category_code": "5814",
       "bank_transaction_code": "CCRD-POSD", "proprietary_code": "12"},
      {"provider_tx_id": "tx-4", "fingerprint": "c1", "booked_at": "2026-12-12",
       "amount_cents": -900, "currency": "EUR", "raw_label": "CB BOULANGERIE",
       "status": "booked", "merchant_category_code": "5462"}
    ]$$::jsonb
  ),
  1,
  'new transactions keep their codes'
);

select results_eq(
  $$select fingerprint, merchant_category_code, bank_transaction_code,
      proprietary_code
    from public.transactions
    where account_id = current_setting('test.account')::uuid
      and merchant_category_code is not null
    order by booked_at$$,
  $$values ('f1', '5814', 'CCRD-POSD', '12'),
      ('c1', '5462', null::text, null::text)$$,
  'stored transactions get the codes they lacked'
);

select lives_ok(
  $$select public.bank_begin_sync(current_setting('test.connection')::uuid, 'scheduled')
    from generate_series(1, 3)$$,
  'three scheduled syncs start'
);

select set_config(
  'test.run',
  public.bank_begin_sync(current_setting('test.connection')::uuid, 'scheduled')::text,
  true
);

select throws_ok(
  $$select public.bank_begin_sync(current_setting('test.connection')::uuid, 'scheduled')$$,
  'Z0429',
  null,
  'a connection is synced unattended at most four times a day'
);

select lives_ok(
  $$select public.bank_begin_sync(current_setting('test.connection')::uuid, 'manual')$$,
  'a sync started by the user is not limited'
);

select lives_ok(
  $$select public.bank_finish_sync(
    current_setting('test.run')::uuid, true, null,
    '{"accounts": 1}'::jsonb)$$,
  'a sync finishes'
);

select ok(
  (select last_synced_at is not null and last_error is null
   from public.bank_connections
   where id = current_setting('test.connection')::uuid),
  'a successful sync records its time'
);

select lives_ok(
  $$select public.bank_finish_sync(
    (select id from public.bank_sync_runs where status = 'running' limit 1),
    false, 'session_expired', null, 'expired')$$,
  'a failed sync is recorded'
);

select results_eq(
  $$select status::text, last_error from public.bank_connections
    where id = current_setting('test.connection')::uuid$$,
  $$values ('expired', 'session_expired')$$,
  'a failed sync can mark the consent as expired'
);

reset role;

-- ---------------------------------------------------------------------------
-- As Alice
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is(
  (select count(*)::int from public.bank_connections),
  1,
  'Alice sees her bank connection'
);

select is(
  (select count(*)::int from public.accounts),
  2,
  'Alice sees her synced account and card'
);

select is(
  (select count(*)::int from public.transactions),
  3,
  'Alice sees the transactions of her account'
);

select is(
  (select count(*)::int from public.bank_sync_runs),
  5,
  'Alice sees the sync runs of her connection'
);

select throws_ok(
  $$select public.bank_session_id(current_setting('test.connection')::uuid)$$,
  '42501',
  null,
  'Alice cannot read the provider session'
);

select throws_ok(
  $$select public.bank_upsert_account(
    current_setting('test.connection')::uuid, 'ref-x', 'uid-x', 'Fake',
    'checking', null, 'EUR')$$,
  '42501',
  null,
  'Alice cannot write bank data'
);

select throws_ok(
  $$select * from private.bank_auth_requests$$,
  '42501',
  null,
  'the private schema is not reachable'
);

select throws_ok(
  $$insert into public.accounts (owner_space_id, kind, name)
    values (current_setting('test.alice_space')::uuid, 'checking', 'Direct')$$,
  '42501',
  null,
  'Alice cannot insert accounts directly'
);

select throws_ok(
  $$update public.accounts set balance_cents = 1$$,
  '42501',
  null,
  'Alice cannot update accounts directly'
);

select throws_ok(
  $$delete from public.transactions$$,
  '42501',
  null,
  'Alice cannot delete transactions directly'
);

select set_config(
  'test.manual',
  public.create_manual_account(
    current_setting('test.alice_space')::uuid, '  Assurance-vie  ',
    'investment', 1000000, 'EUR', 'Linxea'
  )::text,
  true
);

select results_eq(
  $$select name, kind::text, balance_cents, institution_name,
      balance_at is not null
    from public.accounts where id = current_setting('test.manual')::uuid$$,
  $$values ('Assurance-vie', 'investment', 1000000::bigint, 'Linxea', true)$$,
  'Alice creates a manual account'
);

select throws_ok(
  $$select public.create_manual_account(
    current_setting('test.bob_space')::uuid, 'Intrus', 'checking', 0)$$,
  '42501',
  null,
  'Alice cannot create an account in Bob''s space'
);

select throws_ok(
  $$select public.create_manual_account(
    current_setting('test.alice_space')::uuid, '   ', 'checking', 0)$$,
  '23514',
  null,
  'a manual account needs a name'
);

-- Make the stored balance date older, to see it move.
reset role;
update public.accounts set balance_at = '2026-01-01'
where id = current_setting('test.manual')::uuid;
set local role authenticated;

select lives_ok(
  $$select public.update_manual_account(
    current_setting('test.manual')::uuid, 'Assurance-vie', 'investment',
    1000000, 'Linxea')$$,
  'Alice saves a manual account without changing its balance'
);

select is(
  (select balance_at from public.accounts
   where id = current_setting('test.manual')::uuid),
  '2026-01-01'::timestamptz,
  'the balance date stays when the balance is unchanged'
);

select lives_ok(
  $$select public.update_manual_account(
    current_setting('test.manual')::uuid, 'AV', 'investment', 1100000)$$,
  'Alice updates a manual balance'
);

select ok(
  (select balance_at > '2026-01-01' and balance_cents = 1100000
     and institution_name is null
   from public.accounts where id = current_setting('test.manual')::uuid),
  'a new manual balance moves the balance date'
);

select throws_ok(
  $$select public.update_manual_account(
    current_setting('test.account')::uuid, 'Hack', 'checking', 1)$$,
  '22023',
  null,
  'a synced account cannot be edited as a manual one'
);

select lives_ok(
  $$select public.set_account_kind(
    current_setting('test.account')::uuid, 'savings')$$,
  'Alice changes the kind of a synced account'
);

select results_eq(
  $$select kind::text, balance_cents, account_count
    from public.v_net_worth order by kind$$,
  $$values ('investment', 1100000::bigint, 1), ('savings', 123456::bigint, 1)$$,
  'the net worth sums Alice''s accounts by kind, without the card'
);

select results_eq(
  $$select kind::text, expected_balance_cents
    from public.v_net_worth order by kind$$,
  $$values ('investment', null::bigint), ('savings', 130000::bigint)$$,
  'the expected net worth is null for kinds without any expected balance'
);

-- ---------------------------------------------------------------------------
-- As Bob
-- ---------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select is(
  (select count(*)::int from public.bank_connections)
  + (select count(*)::int from public.accounts)
  + (select count(*)::int from public.transactions)
  + (select count(*)::int from public.bank_sync_runs),
  0,
  'Bob sees none of Alice''s bank data'
);

select is(
  (select count(*)::int from public.v_net_worth),
  0,
  'Bob''s net worth ignores Alice''s accounts'
);

select ok(
  not public.can_see_account(current_setting('test.account')::uuid),
  'can_see_account denies Bob'
);

select throws_ok(
  $$select public.update_manual_account(
    current_setting('test.manual')::uuid, 'Mine', 'checking', 0)$$,
  '42501',
  null,
  'Bob cannot edit Alice''s manual account'
);

select throws_ok(
  $$select public.set_account_kind(
    current_setting('test.account')::uuid, 'checking')$$,
  '42501',
  null,
  'Bob cannot change the kind of Alice''s account'
);

select throws_ok(
  $$select public.delete_manual_account(current_setting('test.manual')::uuid)$$,
  '42501',
  null,
  'Bob cannot delete Alice''s manual account'
);

-- ---------------------------------------------------------------------------
-- Anonymous
-- ---------------------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select throws_ok(
  $$select * from public.accounts$$,
  '42501',
  null,
  'anon cannot read accounts'
);

select throws_ok(
  $$select public.create_manual_account(
    current_setting('test.alice_space')::uuid, 'X', 'checking', 0)$$,
  '42501',
  null,
  'anon cannot create accounts'
);

-- ---------------------------------------------------------------------------
-- Clean-up
-- ---------------------------------------------------------------------------

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$select public.delete_manual_account(current_setting('test.manual')::uuid)$$,
  'Alice deletes her manual account'
);

reset role;
set local role service_role;

select throws_ok(
  $$select public.bank_delete_connection(
    current_setting('test.connection')::uuid,
    '22222222-2222-2222-2222-222222222222')$$,
  '42501',
  null,
  'a connection can only be deleted for its owner'
);

select lives_ok(
  $$select public.bank_delete_connection(
    current_setting('test.connection')::uuid,
    '11111111-1111-1111-1111-111111111111')$$,
  'the owner''s connection is deleted'
);

reset role;

select is(
  (select count(*)::int from public.accounts
   where connection_id = current_setting('test.connection')::uuid)
  + (select count(*)::int from vault.secrets where name like 'bank_session_%'),
  0,
  'deleting a connection deletes its accounts and Vault secret'
);

-- A second connection, to check the cascade from the user.
set local role service_role;
select public.bank_save_connection(
  '11111111-1111-1111-1111-111111111111', null, 'enable_banking',
  'session-3', 'Other Bank', 'FR', now() + interval '180 days'
);
reset role;

delete from auth.users where id = '11111111-1111-1111-1111-111111111111';

select is(
  (select count(*)::int from public.bank_connections)
  + (select count(*)::int from public.accounts)
  + (select count(*)::int from public.transactions)
  + (select count(*)::int from vault.secrets where name like 'bank_session_%'),
  0,
  'deleting a user deletes their bank data and Vault secrets'
);

select * from finish();
rollback;
