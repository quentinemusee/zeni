-- A line written by a member is no evidence: what the server recognizes by
-- itself across the accounts of several people rests on what a bank gave.
begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home"; the bank of Bob feeds its joint
-- account and its savings. Bob keeps a current account and a card for
-- himself, that Home does not see. Carol is outside and has no bank.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
   '{"full_name": "Alice Martin"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob Morel"}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com',
   '{"full_name": "Carol Petit"}');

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
  ('c1000000-0000-0000-0000-000000000000',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Bank A', 'FR',
   now() + interval '180 days'),
  ('c2000000-0000-0000-0000-000000000000',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Bank B', 'FR',
   now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card, balance_cents, balance_at)
select v.id::uuid, s.id, v.connection::uuid, v.name,
  v.kind::public.account_kind, v.name, 'EUR', v.is_card, v.balance, now()
from (values
  ('a0000000-0000-0000-0000-000000000000', 'Home', null,
   'c2000000-0000-0000-0000-000000000000', 'joint', 'checking', false, 0),
  ('a0000000-0000-0000-0000-000000000009', 'Home', null,
   'c2000000-0000-0000-0000-000000000000', 'pot', 'savings', false, 30000),
  ('a0000000-0000-0000-0000-000000000001', null,
   '11111111-1111-1111-1111-111111111111',
   'c1000000-0000-0000-0000-000000000000', 'alice', 'checking', false, 0),
  ('a0000000-0000-0000-0000-000000000002', null,
   '22222222-2222-2222-2222-222222222222',
   'c2000000-0000-0000-0000-000000000000', 'bob', 'checking', false, 0),
  ('a0000000-0000-0000-0000-000000000003', null,
   '22222222-2222-2222-2222-222222222222',
   'c2000000-0000-0000-0000-000000000000', 'bob card', 'checking', true, 0)
) as v (id, space, owner, connection, name, kind, is_card, balance)
join public.spaces s
  on s.name = v.space or s.personal_owner_id = v.owner::uuid;

create function pg_temp.home()
returns uuid
language sql
immutable
as $$ select '50000000-0000-0000-0000-000000000001'::uuid $$;

create function pg_temp.who(p_name text)
returns uuid
language sql
as $$
  select p.id from public.profiles p where p.display_name like p_name || '%'
$$;

create function pg_temp.account(p_name text)
returns uuid
language sql
as $$ select a.id from public.accounts a where a.name = p_name $$;

-- Runs a statement as a user of the app.
create function pg_temp.as_user(p_name text, p_sql text)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', pg_temp.who(p_name), 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  reset role;
end;
$$;

-- The bank gives a transaction to an account.
create function pg_temp.bank(
  p_account text,
  p_days_ago integer,
  p_cents bigint,
  p_label text,
  p_counterparty text default null
)
returns void
language sql
as $$
  select public.bank_ingest_transactions(
    pg_temp.account(p_account), null,
    jsonb_build_array(jsonb_build_object(
      'fingerprint', p_label, 'booked_at', current_date - p_days_ago,
      'amount_cents', p_cents, 'raw_label', p_label,
      'counterparty', p_counterparty, 'currency', 'EUR', 'status', 'booked')))
$$;

create function pg_temp.import_id(p_import integer)
returns uuid
language sql
immutable
as $$ select ('10000000-0000-0000-0000-' || lpad(p_import::text, 12, '0'))::uuid $$;

-- A member imports one line of a file into an account; p_import numbers it.
create function pg_temp.import(
  p_who text,
  p_import integer,
  p_account uuid,
  p_days_ago integer,
  p_cents bigint,
  p_label text,
  p_counterparty text default null
)
returns void
language sql
as $$
  select pg_temp.as_user(p_who, format(
    'select public.import_lines(%L, %L, %L)',
    pg_temp.import_id(p_import), p_account,
    jsonb_build_array(jsonb_build_object(
      'line', 1, 'booked_at', current_date - p_days_ago,
      'amount_cents', p_cents, 'raw_label', p_label,
      'counterparty', p_counterparty, 'choice', 'add'))))
$$;

create function pg_temp.undo(p_who text, p_import integer)
returns void
language sql
as $$
  select pg_temp.as_user(p_who, format(
    'select public.undo_import(%L)', pg_temp.import_id(p_import)))
$$;

create function pg_temp.id_of(p_label text)
returns uuid
language sql
as $$
  select t.id from public.transactions t where t.raw_label = p_label
$$;

-- The default name of the category of a transaction with a single split.
create function pg_temp.category_of(p_label text)
returns text
language sql
as $$
  select coalesce(c.name_key, c.system_kind::text)
  from public.transaction_splits s
  join public.categories c on c.id = s.category_id
  where s.transaction_id = pg_temp.id_of(p_label)
$$;

-- A member sorts a transaction of theirs into a default category.
create function pg_temp.sort(p_who text, p_label text, p_key text)
returns void
language sql
as $$
  select pg_temp.as_user(p_who, format(
    'select public.set_transaction_category(%L, %L, false)',
    pg_temp.id_of(p_label),
    (select c.id from public.categories c
     join public.spaces s on s.id = c.space_id
     where s.personal_owner_id = pg_temp.who(p_who) and c.name_key = p_key)))
$$;

-- ---------------------------------------------------------------------------
-- Contributions
-- ---------------------------------------------------------------------------

-- Two transfers left the account Bob hides.
select pg_temp.bank('bob', 10, -40000, 'RETRAIT A');
select pg_temp.bank('bob', 10, -41000, 'RETRAIT B');

select pg_temp.import('Alice', 1, pg_temp.account('joint'), 10, 40000, 'P1');
select is_empty(
  'select * from public.contributions',
  'a transfer a member wrote finds no sender in a hidden account'
);

-- Bob shows it.
insert into public.account_visibilities (account_id, space_id, level)
values (pg_temp.account('bob'), pg_temp.home(), 'full');
select pg_temp.bank('joint', 10, 41000, 'VIR INST');
select results_eq(
  $$select t.raw_label, c.user_id, c.source::text
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id$$,
  $$values ('VIR INST', pg_temp.who('Bob'), 'auto')$$,
  'the one the bank gave still finds the member it left'
);

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

-- Alice paid 90.00 for both: Bob owes her 45.00.
select pg_temp.bank('alice', 40, -9000, 'COURSES');
select pg_temp.as_user('Alice', format(
  'select public.share_expense(%L, %L)', pg_temp.id_of('COURSES'),
  pg_temp.home()));

-- Bob has paid that amount from the account he hides again: Alice asks.
delete from public.account_visibilities;
select pg_temp.bank('bob', 8, -4500, 'VIR ALICE');
select pg_temp.import('Alice', 2, pg_temp.account('alice'), 8, 4500, 'P2');
select is_empty(
  'select * from public.settlements',
  'a line a member wrote is not the other leg of a hidden transfer'
);
select pg_temp.undo('Alice', 2);

-- Alice has received that amount, weeks before: Bob asks, from the joint
-- account.
select pg_temp.bank('alice', 30, 4500, 'REMB');
select pg_temp.import('Bob', 3, pg_temp.account('joint'), 30, -4500, 'P3');
select is_empty(
  'select * from public.settlements',
  'nor a transfer from the common account'
);
select pg_temp.undo('Bob', 3);

insert into public.account_visibilities (account_id, space_id, level)
values
  (pg_temp.account('alice'), pg_temp.home(), 'full'),
  (pg_temp.account('bob'), pg_temp.home(), 'full');
select pg_temp.bank('alice', 7, 4500, 'VIR BOB');
select results_eq(
  'select from_user, to_user, amount_cents, x.transaction_id
    from public.settlements s
    join public.settlement_transfers x on x.settlement_id = s.id',
  $$values (pg_temp.who('Bob'), pg_temp.who('Alice'), 4500::bigint,
    pg_temp.id_of('VIR ALICE'))$$,
  'the two legs the banks gave still settle what is owed'
);

-- ---------------------------------------------------------------------------
-- Shared default categories
-- ---------------------------------------------------------------------------

select pg_temp.bank('alice', 5, -1500, 'PRLV A', 'Zorglub');
select is(
  (select signature from public.transactions where raw_label = 'PRLV A'),
  'ZORGLUB',
  'the bank names who Alice paid'
);

-- Carol writes two lines with that name and sorts one.
select pg_temp.as_user('Carol', format(
  $$select set_config('test.carol', public.create_manual_account(
    %L, 'x', 'checking', 0)::text, true)$$,
  (select id from public.spaces
   where personal_owner_id = pg_temp.who('Carol'))));
select pg_temp.import('Carol', 4, current_setting('test.carol')::uuid, 5,
  -100, 'L1', 'Zorglub');
select pg_temp.import('Carol', 5, current_setting('test.carol')::uuid, 5,
  -200, 'L2', 'Zorglub');
select pg_temp.sort('Carol', 'L1', 'sport');

select is(
  pg_temp.category_of('PRLV A'),
  'uncategorized',
  'the lines a user wrote do not sort the transactions of another'
);
select is(
  pg_temp.category_of('L2'),
  'uncategorized',
  'nor tell that someone else has that name'
);

-- Bob pays there too, and Alice sorts what her bank gave.
select pg_temp.bank('bob', 5, -1700, 'PRLV B', 'Zorglub');
select pg_temp.sort('Alice', 'PRLV A', 'groceries');
select is(
  pg_temp.category_of('PRLV B'),
  'groceries',
  'what banks gave to two spaces makes a shared default'
);
select is(
  pg_temp.category_of('L2'),
  'groceries',
  'that a line from a file takes too'
);

-- ---------------------------------------------------------------------------
-- Card mirrors
-- ---------------------------------------------------------------------------

select pg_temp.bank('bob card', 3, -1234, 'CAFE');
select pg_temp.import('Alice', 6, pg_temp.account('joint'), 3, -1234, 'P6');
select is(
  (select mirror_of from public.transactions where raw_label = 'CAFE'),
  null,
  'a line written in the common account takes no card payment of another space'
);
select is(
  (select count(*)::integer from public.transaction_splits
   where transaction_id = pg_temp.id_of('CAFE')),
  1,
  'which keeps its category'
);

select pg_temp.bank('bob card', 3, -777, 'THE');
select pg_temp.import('Bob', 7, pg_temp.account('bob'), 3, -777, 'P7');
select is(
  (select mirror_of from public.transactions where raw_label = 'THE'),
  pg_temp.id_of('P7'),
  'the file of an account of the same space still shows the card payments'
);

select pg_temp.bank('joint', 3, -1234, 'CB CAFE');
select isnt(
  (select mirror_of from public.transactions where raw_label = 'CAFE'),
  null,
  'and so does what the bank gives to the common account'
);

-- ---------------------------------------------------------------------------
-- A project whose account leaves the space
-- ---------------------------------------------------------------------------

create function pg_temp.savings_need()
returns bigint
language plpgsql
as $$
declare
  result bigint;
begin
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', pg_temp.who('Alice'), 'role', 'authenticated')::text, true);
  set local role authenticated;
  select n.amount_cents into result
  from public.contribution_need(
    '50000000-0000-0000-0000-000000000001',
    date_trunc('month', current_date)::date) n
  where n.kind = 'savings';
  reset role;
  return result;
end;
$$;

select pg_temp.as_user('Alice', format(
  $$select public.create_project(%L, 'Voyage', 100000, %L, %L)$$,
  pg_temp.home(), date_trunc('month', current_date)::date + 14,
  pg_temp.account('pot')));
select is(
  pg_temp.savings_need(), 70000::bigint,
  'a project asks for what its account lacks'
);

select pg_temp.as_user('Bob', format(
  'select public.unshare_account(%L)', pg_temp.account('pot')));
update public.accounts set balance_cents = 50000 where name = 'pot';
select is(
  (select account_id from public.savings_goals where name = 'Voyage'),
  null,
  'a project stops following an account that leaves its space'
);
select is(
  pg_temp.savings_need(), 100000::bigint,
  'and the need no longer tells its balance'
);

-- A link left from before.
update public.savings_goals set account_id = pg_temp.account('pot')
where name = 'Voyage';
select is(
  pg_temp.savings_need(), 100000::bigint,
  'nor through a link that stayed'
);

-- ---------------------------------------------------------------------------
-- Lines from a file that reach a common account through a merge
-- ---------------------------------------------------------------------------

-- The bank of Alice knows the joint account too; she writes a line in her
-- copy of it, then shares it: it merges into the one Home has.
insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card, balance_at)
select 'a0000000-0000-0000-0000-000000000004', s.id,
  'c1000000-0000-0000-0000-000000000000', 'alice joint', 'checking',
  'alice joint', 'EUR', false, now()
from public.spaces s where s.personal_owner_id = pg_temp.who('Alice');
select private.set_account_identity(v.connection::uuid, v.ref,
  'FR7630001007941234567890185')
from (values
  ('c1000000-0000-0000-0000-000000000000', 'alice joint'),
  ('c2000000-0000-0000-0000-000000000000', 'joint')
) as v (connection, ref);

select pg_temp.bank('bob', 15, -43000, 'RETRAIT C');
select pg_temp.import('Alice', 8, pg_temp.account('alice joint'), 15, 43000,
  'P8');
select pg_temp.as_user('Alice', format(
  'select public.share_account(%L, %L)', pg_temp.account('alice joint'),
  pg_temp.home()));

select results_eq(
  $$select account_id, import_id from public.transactions
    where raw_label = 'P8'$$,
  $$values (pg_temp.account('joint'), pg_temp.import_id(8))$$,
  'a line from a file keeps its import through a merge'
);
select pg_temp.as_user('Bob', $$select set_config('test.listed', (
  select count(*) from public.account_imports
  where id = '10000000-0000-0000-0000-000000000008')::text, true)$$);
select is(
  current_setting('test.listed'), '1',
  'which the other members of the space see'
);
select is_empty(
  $$select * from public.contributions
    where transaction_id = pg_temp.id_of('P8')$$,
  'it is still no evidence'
);
select pg_temp.undo('Bob', 8);
select is_empty(
  $$select * from public.transactions where raw_label = 'P8'$$,
  'and a member of the space takes it back'
);

select * from finish();
rollback;
