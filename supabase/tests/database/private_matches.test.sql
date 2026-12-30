-- What only a hidden account explains is told to its owner, not to the space:
-- the transfers to the joint account and the repayments between members.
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

create function pg_temp.id_of(p_label text)
returns uuid
language sql
as $$
  select t.id from public.transactions t where t.raw_label = p_label
$$;

-- What a member reads as the app does.
create function pg_temp.asked(p_name text)
returns table (label text, sender uuid)
language plpgsql
as $$
begin
  perform pg_temp.as_user(p_name, $q$
    create temporary table answers on commit drop as
    select x.transaction_id, x.user_id
    from public.contribution_transfers(
      '50000000-0000-0000-0000-000000000001') x
    where x.status = 'unknown'
  $q$);
  return query select t.raw_label, a.user_id
  from pg_temp.answers a join public.transactions t on t.id = a.transaction_id
  order by 1;
  drop table pg_temp.answers;
end;
$$;

create function pg_temp.payments(p_name text)
returns table (from_user uuid, to_user uuid, days_ago integer)
language plpgsql
as $$
begin
  perform pg_temp.as_user(p_name, $q$
    create temporary table payments on commit drop as
    select * from public.settle_plan_payments(
      '50000000-0000-0000-0000-000000000001')
  $q$);
  return query select p.from_user, p.to_user, current_date - p.booked_on
  from pg_temp.payments p;
  drop table pg_temp.payments;
end;
$$;

-- What a member reads of the transfer behind the settlements.
create function pg_temp.transfers_read_by(p_name text)
returns table (field uuid, link bigint)
language plpgsql
as $$
begin
  perform pg_temp.as_user(p_name, $q$
    create temporary table read on commit drop as
    select s.transaction_id as field,
      (select count(*) from public.settlement_transfers) as link
    from public.settlements s
  $q$);
  return query select r.field, r.link from pg_temp.read r;
  drop table pg_temp.read;
end;
$$;

-- ---------------------------------------------------------------------------
-- Contributions
-- ---------------------------------------------------------------------------

select pg_temp.bank('bob', 11, -40000, 'VERS COMMUN');
select pg_temp.bank('joint', 10, 40000, 'VIR INST');
select is_empty(
  'select * from public.contributions',
  'a transfer that left a hidden account is not told'
);
select is_empty(
  $$select * from pg_temp.asked('Bob')$$,
  'nor asked in a space that expects no contribution'
);

insert into public.contribution_plans
  (space_id, valid_from, mode, need_cents, computed_cents, currency, due_day,
   shares)
values (pg_temp.home(), date_trunc('month', current_date)::date, 'equal',
  1000000, 0, 'EUR', 5, '{}');
select results_eq(
  $$select * from pg_temp.asked('Bob')$$,
  $$values ('VIR INST', null::uuid)$$,
  'its owner is asked whether it is theirs'
);
select is_empty(
  $$select * from pg_temp.asked('Alice')$$,
  'and nobody else learns that there is a question'
);
select is_empty(
  $$select * from pg_temp.asked('Carol')$$,
  'nor who is outside'
);

-- The level that only shows the balance is no more than none.
insert into public.account_visibilities (account_id, space_id, level)
values (pg_temp.account('bob'), pg_temp.home(), 'balance');
select private.match_contributions(pg_temp.home());
select is_empty(
  'select * from public.contributions',
  'a space that only sees the balance is not told either'
);
delete from public.account_visibilities;

select pg_temp.as_user('Bob', format(
  'select public.set_contribution(%L, %L)', pg_temp.id_of('VIR INST'),
  pg_temp.who('Bob')));
select results_eq(
  'select user_id, source::text from public.contributions',
  $$values (pg_temp.who('Bob'), 'manual')$$,
  'the answer of the owner tells the space'
);
select is_empty(
  $$select * from pg_temp.asked('Bob')$$,
  'and closes the question'
);
select pg_temp.bank('joint', 3, 45000, 'VIR INST 27');
select is(
  (select count(*) from public.contributions
   where user_id = pg_temp.who('Bob')),
  2::bigint,
  'the next transfers with that label are theirs without a question'
);

-- Shown in full, an account says it all as before; a hidden one of the other
-- member does not make it doubtful: that doubt would tell what is on it.
select pg_temp.bank('alice', 7, -52000, 'EPARGNE');
select pg_temp.bank('bob', 7, -52000, 'VERS COMMUN 2');
insert into public.account_visibilities (account_id, space_id, level)
values (pg_temp.account('bob'), pg_temp.home(), 'full');
select pg_temp.bank('joint', 6, 52000, 'DEPOT');
select results_eq(
  $$select user_id, source::text from public.contributions
    where transaction_id = pg_temp.id_of('DEPOT')$$,
  $$values (pg_temp.who('Bob'), 'auto')$$,
  'an account the space sees in full still tells who a transfer comes from'
);
delete from public.account_visibilities;

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

-- Alice paid 90.00 for both: Bob owes her 45.00, and has paid it.
select pg_temp.bank('alice', 40, -9000, 'COURSES');
select pg_temp.as_user('Alice', format(
  'select public.share_expense(%L, %L)', pg_temp.id_of('COURSES'),
  pg_temp.home()));
select is_empty(
  $$select * from pg_temp.payments('Bob')$$,
  'no transfer, nothing to suggest'
);
select pg_temp.bank('bob', 8, -4500, 'VIR ALICE');
select results_eq(
  $$select * from pg_temp.payments('Bob')$$,
  $$values (pg_temp.who('Bob'), pg_temp.who('Alice'), 8)$$,
  'who owes is told the day they may have paid'
);
select is_empty(
  $$select * from pg_temp.payments('Alice')$$,
  'who is owed learns nothing of it'
);
select pg_temp.bank('alice', 7, 4500, 'VIR BOB');
select is_empty(
  'select * from public.settlements',
  'two legs on hidden accounts settle nothing by themselves'
);
select results_eq(
  $$select * from pg_temp.payments('Alice')$$,
  $$values (pg_temp.who('Bob'), pg_temp.who('Alice'), 7)$$,
  'who is owed is told of what they received'
);
select is_empty(
  $$select * from pg_temp.payments('Carol')$$,
  'who is outside is told nothing'
);

-- One leg shown is not enough: the settlement would tell the other.
insert into public.account_visibilities (account_id, space_id, level)
values (pg_temp.account('alice'), pg_temp.home(), 'full');
select private.match_settlements(pg_temp.home());
select is_empty(
  'select * from public.settlements',
  'nor does one leg out of two that the space sees'
);
insert into public.account_visibilities (account_id, space_id, level)
values (pg_temp.account('bob'), pg_temp.home(), 'full');
select private.match_settlements(pg_temp.home());
select results_eq(
  'select from_user, to_user, amount_cents from public.settlements',
  $$values (pg_temp.who('Bob'), pg_temp.who('Alice'), 4500::bigint)$$,
  'two legs the space sees settle the debt'
);

-- ---------------------------------------------------------------------------
-- The transfer behind a settlement
-- ---------------------------------------------------------------------------

select results_eq(
  $$select * from pg_temp.transfers_read_by('Alice')$$,
  $$values (pg_temp.id_of('VIR ALICE'), 1::bigint)$$,
  'who reads the account is given the transfer, as before'
);
delete from public.account_visibilities;
select results_eq(
  $$select * from pg_temp.transfers_read_by('Alice')$$,
  $$values (null::uuid, 0::bigint)$$,
  'who does not, or no longer, only sees the settlement'
);
select results_eq(
  $$select * from pg_temp.transfers_read_by('Bob')$$,
  $$values (pg_temp.id_of('VIR ALICE'), 1::bigint)$$,
  'and its owner keeps it'
);
delete from public.transactions where raw_label = 'VIR ALICE';
select results_eq(
  $$select count(*), (select count(*) from public.settlement_transfers)
    from public.settlements$$,
  'values (1::bigint, 0::bigint)',
  'a settlement outlives its transfer'
);

select * from finish();
rollback;
