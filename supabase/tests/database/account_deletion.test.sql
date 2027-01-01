-- Deleting an account (milestone 8): nothing of the user is left anywhere,
-- and the data of the others stays whole.
--
-- Everything of Alice's has an id starting with a11ce or carries her name:
-- the tests look for both in every row of every table.
begin;

create extension if not exists pgtap with schema extensions;

select plan(29);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice shares "Home" with Bob and Carol, already left "Trip" and
-- "Ski", where the others still are, and is the last one in "Club", which
-- Bob left.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('a11ce000-0000-0000-0000-000000000001', 'alicia@zorglub.example',
   '{"full_name": "Alicia Zorglub"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob"}'),
  ('44444444-4444-4444-4444-444444444444', 'carol@example.com',
   '{"full_name": "Carol"}');

insert into public.spaces (id, kind, name, shared_expense_mode)
values
  ('50000000-0000-0000-0000-000000000001', 'shared', 'Home',
   'common_balanced'),
  ('50000000-0000-0000-0000-000000000002', 'shared', 'Trip',
   'common_balanced'),
  ('50000000-0000-0000-0000-000000000003', 'shared', 'Ski',
   'common_balanced'),
  ('50000000-0000-0000-0000-000000000004', 'shared', 'Club',
   'common_balanced');
insert into public.space_members (space_id, user_id, role, joined_at)
select s.id, u.id, case when x.rank = 1 then 'owner' else 'member' end::public.space_role,
  now() - interval '1 day' + x.rank * interval '1 hour'
from (values
  ('Home', 'Alicia', 1), ('Home', 'Bob', 2), ('Home', 'Carol', 3),
  ('Trip', 'Bob', 1), ('Trip', 'Carol', 2), ('Trip', 'Alicia', 3),
  ('Ski', 'Bob', 1), ('Ski', 'Carol', 2), ('Ski', 'Alicia', 3),
  ('Club', 'Bob', 1), ('Club', 'Alicia', 2)
) as x (space, who, rank)
join public.spaces s on s.name = x.space
join public.profiles u on u.display_name like x.who || '%';

-- Two banks for Alice, one of them also Bob's.
insert into public.bank_connections (id, owner_id, provider,
  institution_name, institution_country, consent_expires_at)
values
  ('a11ce000-0000-0000-0000-0000000000c1',
   'a11ce000-0000-0000-0000-000000000001', 'enable_banking', 'Big Bank',
   'FR', now() + interval '90 days'),
  ('a11ce000-0000-0000-0000-0000000000c2',
   'a11ce000-0000-0000-0000-000000000001', 'enable_banking', 'Zorglub Bank',
   'FR', now() + interval '90 days'),
  ('33333333-3333-3333-3333-333333333332',
   '22222222-2222-2222-2222-222222222222', 'enable_banking', 'Big Bank',
   'FR', now() + interval '90 days'),
  ('33333333-3333-3333-3333-333333333334',
   '44444444-4444-4444-4444-444444444444', 'enable_banking', 'Other Bank',
   'FR', now() + interval '90 days');
insert into private.bank_connection_sessions (connection_id, vault_secret_id)
select c.id, vault.create_secret('session', 'bank_session_' || c.id)
from public.bank_connections c;

-- Each has their account; Home has two joint accounts that Alice and Bob
-- feed, and one that only Alice feeds.
insert into public.accounts (id, owner_space_id, connection_id,
  provider_account_ref, kind, name, institution_name, currency)
select x.id::uuid, coalesce(x.space::uuid, s.id), x.connection::uuid, x.id,
  'checking', x.name, 'Bank', 'EUR'
from (values
  ('a11ce000-0000-0000-0000-0000000000a1', null,
   'a11ce000-0000-0000-0000-0000000000c1',
   'a11ce000-0000-0000-0000-000000000001', 'Main'),
  ('a0000000-0000-0000-0000-000000000001',
   '50000000-0000-0000-0000-000000000001',
   'a11ce000-0000-0000-0000-0000000000c1', null, 'Joint'),
  ('a0000000-0000-0000-0000-000000000003',
   '50000000-0000-0000-0000-000000000001',
   '33333333-3333-3333-3333-333333333332', null, 'Holidays'),
  ('a11ce000-0000-0000-0000-0000000000a2',
   '50000000-0000-0000-0000-000000000001',
   'a11ce000-0000-0000-0000-0000000000c2', null, 'Garden'),
  ('a0000000-0000-0000-0000-000000000002', null,
   '33333333-3333-3333-3333-333333333332',
   '22222222-2222-2222-2222-222222222222', 'Bob'),
  ('a0000000-0000-0000-0000-000000000004', null,
   '33333333-3333-3333-3333-333333333334',
   '44444444-4444-4444-4444-444444444444', 'Carol')
) as x (id, space, connection, owner, name)
left join public.spaces s on s.personal_owner_id = x.owner::uuid;
insert into public.account_sources (connection_id, provider_account_ref,
  account_id, owner_id)
values
  ('33333333-3333-3333-3333-333333333332', 'joint',
   'a0000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222'),
  ('a11ce000-0000-0000-0000-0000000000c1', 'holidays',
   'a0000000-0000-0000-0000-000000000003',
   'a11ce000-0000-0000-0000-000000000001');

insert into public.transactions (id, account_id, fingerprint, booked_at,
  amount_cents, currency, raw_label, status)
select x.id::uuid, x.account::uuid, x.id, current_date - 5, x.cents,
  case x.label when 'MUSEUM' then 'USD' else 'EUR' end, x.label, 'booked'
from (values
  ('a11ce000-0000-0000-0000-0000000000b1',
   'a11ce000-0000-0000-0000-0000000000a1', 250000, 'SALARY ZORGLUB'),
  ('a11ce000-0000-0000-0000-0000000000b2',
   'a11ce000-0000-0000-0000-0000000000a1', -6000, 'MARKET'),
  ('a11ce000-0000-0000-0000-0000000000b3',
   'a11ce000-0000-0000-0000-0000000000a1', -6000, 'HOTEL'),
  ('a11ce000-0000-0000-0000-0000000000b4',
   'a11ce000-0000-0000-0000-0000000000a1', -2000, 'SKI PASS'),
  ('a11ce000-0000-0000-0000-0000000000b5',
   'a11ce000-0000-0000-0000-0000000000a2', -1500, 'FLOWERS'),
  ('b0000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000001', -80000, 'RENT'),
  ('b0000000-0000-0000-0000-000000000008',
   'a0000000-0000-0000-0000-000000000001', 45000, 'MONTHLY TRANSFER'),
  ('b0000000-0000-0000-0000-000000000002',
   'a0000000-0000-0000-0000-000000000004', -3000, 'TAXI'),
  ('b0000000-0000-0000-0000-000000000003',
   'a0000000-0000-0000-0000-000000000002', -9000, 'RESTAURANT'),
  ('b0000000-0000-0000-0000-000000000004',
   'a0000000-0000-0000-0000-000000000002', -4000, 'CLUB FEE'),
  ('b0000000-0000-0000-0000-000000000005',
   'a0000000-0000-0000-0000-000000000004', -6000, 'TRAIN'),
  ('b0000000-0000-0000-0000-000000000006',
   'a0000000-0000-0000-0000-000000000004', -1000, 'MUSEUM'),
  ('b0000000-0000-0000-0000-000000000007',
   'a0000000-0000-0000-0000-000000000004', -2000, 'FONDUE')
) as x (id, account, cents, label);
-- The taxi of the joint account comes from a file that Alice once imported.
insert into public.account_imports (id, account_id, imported_by, first_on,
  last_on, added_count, counted_until, old_balance_cents)
values
  ('10000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000004',
   'a11ce000-0000-0000-0000-000000000001', current_date - 5,
   current_date - 5, 1, current_date, 0);
update public.transactions
set import_id = '10000000-0000-0000-0000-000000000001'
where id = 'b0000000-0000-0000-0000-000000000002';
select private.refresh_account_transactions(a.id) from public.accounts a;

-- Runs a statement as a user of the app.
create function pg_temp.as_user(p_name text, p_sql text)
returns void
language plpgsql
as $$
declare
  user_id uuid := (select p.id from public.profiles p
                   where p.display_name like p_name || '%');
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', user_id, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  reset role;
end;
$$;

-- Shares a whole expense: in equal parts, or p_shares ({name: cents}).
create function pg_temp.share(
  p_name text,
  p_label text,
  p_space text,
  p_shares jsonb default null
)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    'select public.share_expense(%L, %L, p_shares => %L)', t.id, s.id, (
      select jsonb_agg(jsonb_build_object('user_id', p.id,
        'amount_cents', x.value))
      from jsonb_each(p_shares) x
      join public.profiles p on p.display_name like x.key || '%'
    )))
  from public.transactions t, public.spaces s
  where t.raw_label = p_label and s.name = p_space;
$$;

create function pg_temp.settle(
  p_space text,
  p_from text,
  p_to text,
  p_cents bigint
)
returns void
language sql
as $$
  select pg_temp.as_user(p_from, format(
    'select public.record_settlement(%L, %L, %L, %s, %L)',
    s.id, f.id, t.id, p_cents, 'EUR'))
  from public.spaces s, public.profiles f, public.profiles t
  where s.name = p_space and f.display_name like p_from || '%'
    and t.display_name like p_to || '%';
$$;

create function pg_temp.leave(p_name text, p_space text)
returns void
language sql
as $$
  select pg_temp.as_user(p_name,
    format('select public.leave_space(%L)', s.id))
  from public.spaces s where s.name = p_space;
$$;

-- What each is owed (or owes) in a space.
create function pg_temp.balances(p_space text)
returns table (who text, cents bigint)
language sql
as $$
  select p.display_name, n.net_cents
  from public.spaces s
  cross join lateral private.space_nets(s.id) n
  join public.profiles p on p.id = n.user_id
  where s.name = p_space
  order by 1;
$$;

-- The shares and the settlements of a space.
create function pg_temp.accounts_of(p_space text)
returns table (what text, who text, cents bigint)
language sql
as $$
  select x.what, x.who, x.cents
  from (
    select e.space_id, t.raw_label, p.display_name, x.amount_cents
    from public.shared_expenses e
    join public.transactions t on t.id = e.transaction_id
    join public.shared_expense_shares x on x.transaction_id = t.id
    join public.profiles p on p.id = x.user_id
    union all
    select x.space_id, 'to ' || t.display_name, f.display_name, x.amount_cents
    from public.settlements x
    join public.profiles f on f.id = x.from_user
    join public.profiles t on t.id = x.to_user
  ) x (space_id, what, who, cents)
  join public.spaces s on s.id = x.space_id
  where s.name = p_space
  order by x.what collate "C", x.who;
$$;

-- Home: each paid for the three.
select pg_temp.share('Alicia', 'MARKET', 'Home');
select pg_temp.share('Carol', 'TAXI', 'Home');
select pg_temp.share('Bob', 'RESTAURANT', 'Home');
select pg_temp.settle('Home', 'Bob', 'Alicia', 500);

-- Trip: Bob owes Alice, who owes Carol as much: Bob paid Carol. Alice also
-- owes Carol dollars.
select pg_temp.share('Alicia', 'HOTEL', 'Trip',
  '{"Alicia": -3000, "Bob": -3000}');
select pg_temp.share('Carol', 'TRAIN', 'Trip',
  '{"Alicia": -3000, "Carol": -3000}');
select pg_temp.share('Carol', 'MUSEUM', 'Trip', '{"Alicia": -1000}');
select pg_temp.settle('Trip', 'Bob', 'Carol', 3000);
select pg_temp.leave('Alicia', 'Trip');

-- Ski: Bob owes Carol, who owes Alice as much: Bob paid Alice.
select pg_temp.share('Alicia', 'SKI PASS', 'Ski',
  '{"Alicia": -1000, "Carol": -1000}');
select pg_temp.share('Carol', 'FONDUE', 'Ski',
  '{"Carol": -1000, "Bob": -1000}');
select pg_temp.settle('Ski', 'Bob', 'Alicia', 1000);
select pg_temp.leave('Alicia', 'Ski');

select pg_temp.share('Bob', 'CLUB FEE', 'Club');
select pg_temp.leave('Bob', 'Club');

-- Requests: a budget and two default splits agreed by all; a budget of
-- Alice's and one of Carol's that wait for Bob, and one of Bob's that only
-- waits for Alice.
create function pg_temp.answer(p_name text)
returns void
language sql
as $$
  select pg_temp.as_user(p_name,
    format('select public.respond_to_request(%L, true)', r.id))
  from public.space_requests r where r.status = 'pending';
$$;

create function pg_temp.budget(p_name text, p_category uuid, p_cents bigint)
returns void
language sql
as $$
  select pg_temp.as_user(p_name, format(
    $q$select public.set_budget('50000000-0000-0000-0000-000000000001', %L, %s)$q$,
    p_category, p_cents));
$$;

select pg_temp.budget('Alicia', null, 50000);
select pg_temp.answer('Bob');
select pg_temp.answer('Carol');
select pg_temp.as_user(x.who, format(
  $$select public.set_expense_split('50000000-0000-0000-0000-000000000001',
    %L)$$, x.split))
from (values
  ('Alicia', '{"a11ce000-0000-0000-0000-000000000001": 100}'),
  ('Bob', '{"a11ce000-0000-0000-0000-000000000001": 50,
    "22222222-2222-2222-2222-222222222222": 30,
    "44444444-4444-4444-4444-444444444444": 20}')
) as x (who, split);
select pg_temp.answer(x.who)
from (values ('Alicia'), ('Bob'), ('Carol')) as x (who);

-- What each pays to the joint account, since last month and as agreed anew;
-- the transfers are expected on the last day, still to come.
insert into public.contribution_plans
values ('50000000-0000-0000-0000-000000000001',
  (date_trunc('month', current_date) - interval '1 month')::date, 'custom',
  90000, 0, 'EUR', 31,
  '{"a11ce000-0000-0000-0000-000000000001": 45000,
    "22222222-2222-2222-2222-222222222222": 45000}');
select pg_temp.as_user('Bob',
  $$select public.propose_contributions('50000000-0000-0000-0000-000000000001',
    'custom', 100000, 31, '{"a11ce000-0000-0000-0000-000000000001": 50000,
      "22222222-2222-2222-2222-222222222222": 30000,
      "44444444-4444-4444-4444-444444444444": 20000}')$$);
select pg_temp.answer(x.who) from (values ('Alicia'), ('Carol')) as x (who);
select pg_temp.as_user('Bob',
  $$select public.set_contribution('b0000000-0000-0000-0000-000000000008',
    'a11ce000-0000-0000-0000-000000000001')$$);

select pg_temp.budget('Alicia', null, 60000);
insert into public.categories (id, space_id, name, created_by)
values ('d0000000-0000-0000-0000-000000000001',
  '50000000-0000-0000-0000-000000000001', 'Plants',
  'a11ce000-0000-0000-0000-000000000001');
select pg_temp.budget('Carol', c.id, 9000)
from public.categories c
where c.space_id = '50000000-0000-0000-0000-000000000001'
  and c.name_key = 'rent';
select pg_temp.budget('Bob', 'd0000000-0000-0000-0000-000000000001', 7000);
select pg_temp.as_user('Carol',
  format('select public.respond_to_request(%L, true)', r.id))
from public.space_requests r
where r.status = 'pending' and r.payload ->> 'amount_cents' = '7000';

-- What else Alice made in Home, and has alone.
create temporary table spaces_of_alice on commit drop as
select s.id, x.prefix
from (values ('a11ce000', null), ('d0000000', 'Home')) as x (prefix, name)
join public.spaces s on s.name = x.name
  or (x.name is null
    and s.personal_owner_id = 'a11ce000-0000-0000-0000-000000000001');

insert into public.categorization_rules (space_id, match_kind, pattern,
  category_id, created_by)
select x.id, 'contains', 'RENT', c.id, 'a11ce000-0000-0000-0000-000000000001'
from pg_temp.spaces_of_alice x
join public.categories c on c.space_id = x.id and c.name_key = 'rent';
insert into public.savings_goals (space_id, kind, target_cents, currency,
  created_by)
select x.id, 'monthly', 10000, 'EUR', 'a11ce000-0000-0000-0000-000000000001'
from pg_temp.spaces_of_alice x;
insert into public.ignored_series (space_id, signature, direction, currency)
select x.id, 'MEALS', -1, 'EUR' from pg_temp.spaces_of_alice x;
insert into public.provisions (id, space_id, name, amount_cents, currency,
  starts_on, created_by)
select (x.prefix || '-0000-0000-0000-0000000000f1')::uuid, x.id, 'Insurance',
  30000, 'EUR', date_trunc('month', current_date),
  'a11ce000-0000-0000-0000-000000000001'
from pg_temp.spaces_of_alice x;
insert into public.provision_due_dates (provision_id, due_month, due_day)
select p.id, 1, 15 from public.provisions p;
insert into public.provision_matches (transaction_id, provision_id, due_on,
  kind)
values
  ('a11ce000-0000-0000-0000-0000000000b2',
   'a11ce000-0000-0000-0000-0000000000f1', current_date, 'manual'),
  ('b0000000-0000-0000-0000-000000000001',
   'd0000000-0000-0000-0000-0000000000f1', current_date, 'manual');
insert into public.space_invitations (token, space_id, created_by)
values ('invitation', '50000000-0000-0000-0000-000000000001',
  'a11ce000-0000-0000-0000-000000000001');
insert into public.budgets (id, space_id, currency)
select 'a11ce000-0000-0000-0000-0000000000e1', x.id, 'EUR'
from pg_temp.spaces_of_alice x where x.prefix = 'a11ce000';
insert into public.budget_versions (budget_id, valid_from, amount_cents)
values ('a11ce000-0000-0000-0000-0000000000e1',
  date_trunc('month', current_date), 10000);
insert into public.account_visibilities (account_id, space_id, level)
values
  ('a11ce000-0000-0000-0000-0000000000a1',
   '50000000-0000-0000-0000-000000000001', 'full'),
  ('a0000000-0000-0000-0000-000000000002',
   '50000000-0000-0000-0000-000000000001', 'full');

-- What the server keeps for itself, for each user or each bank; Alice once
-- used "Former Zorglub Bank".
insert into public.bank_sync_runs (connection_id, trigger)
select c.id, 'manual' from public.bank_connections c;
insert into private.bank_auth_requests (owner_id, institution_name,
  institution_country)
select p.id, 'Big Bank', 'FR' from public.profiles p;
insert into private.account_identities (connection_id, provider_account_ref,
  identity)
select c.id, 'joint', 'joint' from public.bank_connections c;
insert into private.remittance_backfills (account_id)
select a.id from public.accounts a;
create temporary table banks on commit drop as
select unnest(array['Big Bank', 'Zorglub Bank', 'Former Zorglub Bank']) as name;
insert into private.label_noise (institution_name, token)
select b.name, 'ZORGLUB' from pg_temp.banks b;
insert into private.label_context (institution_name, token)
select b.name, 'ZORGLUB' from pg_temp.banks b;
insert into private.label_reference_lines (institution_name, line_count,
  position)
select b.name, 1, 1 from pg_temp.banks b;

-- Notifications: settings, devices, and an inbox for each.
insert into public.space_alert_mutes (user_id, space_id)
select m.user_id, m.space_id from public.space_members m
join public.spaces s on s.id = m.space_id and s.name = 'Home';
insert into public.alert_thresholds (user_id, budget_id, percents)
select m.user_id, b.id, '{50}'
from public.budgets b join public.space_members m on m.space_id = b.space_id;
insert into private.alert_events (user_id, budget_id, month, percent)
select t.user_id, t.budget_id, date_trunc('month', current_date), 50
from public.alert_thresholds t where t.budget_id is not null;
insert into private.devices (token, user_id, locale)
select 'token of ' || p.display_name, p.id, 'fr' from public.profiles p;
insert into private.known_series (space_id, signature, currency,
  transaction_id)
select s.space_id, t.raw_label, 'EUR', t.id
from public.transactions t
join public.transaction_splits s on s.transaction_id = t.id
where t.raw_label in ('MARKET', 'RENT');
update public.bank_connections set last_synced_at = now();
select public.evaluate_alerts(array_agg(c.id)) from public.bank_connections c;
insert into public.notifications (user_id, kind, payload)
select c.owner_id, 'consent_expiring',
  jsonb_build_object('connection_id', c.id)
from public.bank_connections c;

-- Everyone sent a change made offline.
insert into public.applied_changes (user_id, operation_id, kind, outcome)
select p.id, gen_random_uuid(), 'sort', 'applied' from public.profiles p;

-- The transfer behind a repayment to Alice, and the pushes everyone got from
-- everyone.
insert into public.settlement_transfers (settlement_id, transaction_id)
select x.id, 'a11ce000-0000-0000-0000-0000000000b1'
from public.settlements x
where 'a11ce000-0000-0000-0000-000000000001' in (x.from_user, x.to_user)
order by x.id
limit 1;
insert into private.request_push_counts (user_id, author_id, pushes)
select u.id, a.id, 1 from public.profiles u join public.profiles a
  on a.id <> u.id
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Every row of every table
-- ---------------------------------------------------------------------------

create function pg_temp.all_tables()
returns setof text
language sql
as $$
  select format('%I.%I', n.nspname, c.relname)
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where c.relkind = 'r'
    and (n.nspname in ('public', 'private')
      or c.oid in ('auth.users'::regclass, 'vault.secrets'::regclass));
$$;

create function pg_temp.all_rows()
returns table (name text, content jsonb)
language plpgsql
as $$
declare
  t text;
begin
  for t in select * from pg_temp.all_tables() loop
    return query execute format(
      $q$select %L::text, to_jsonb(t) - '{version,updated_at}'::text[]
        from %s t$q$, t, t);
  end loop;
end;
$$;

create function pg_temp.is_of_alice(p_content jsonb)
returns boolean
language sql
as $$
  select p_content::text ~* current_setting('test.alice');
$$;

select set_config('test.alice', 'a11ce000|zorglub|' || s.id, true)
from public.spaces s
where s.personal_owner_id = 'a11ce000-0000-0000-0000-000000000001';

create temporary table before_rows on commit drop as
select * from pg_temp.all_rows();

-- A new table fails here: give Alice a row of it above. The sessions still to
-- close say nothing of whose they are, and the exchange rates are nobody's.
select results_eq(
  $$select t.name from pg_temp.all_tables() as t (name)
    where not exists (
      select 1 from pg_temp.before_rows b
      where b.name = t.name and pg_temp.is_of_alice(b.content)
    )$$,
  $$values ('private.default_categories'), ('private.bank_sessions_to_close'),
    ('public.exchange_rates')$$,
  'every table that can has something of Alice''s'
);

-- ---------------------------------------------------------------------------
-- Preparing the deletion
-- ---------------------------------------------------------------------------

select is(
  array(
    select r.name from unnest(array['anon', 'authenticated', 'service_role'])
      as r (name)
    where has_function_privilege(r.name,
      'public.prepare_account_deletion(uuid)', 'execute')
  ),
  array['service_role'],
  'only the server prepares a deletion'
);

set local role service_role;
select lives_ok(
  $$select public.prepare_account_deletion(
    'a11ce000-0000-0000-0000-000000000001')$$,
  'an account is prepared for its deletion'
);
reset role;

select is_empty(
  $$select name from pg_temp.all_rows()
    where pg_temp.is_of_alice(content)
      and name in ('public.bank_connections', 'public.accounts',
        'public.transactions', 'public.shared_expenses',
        'public.shared_expense_shares', 'public.settlements',
        'private.bank_connection_sessions', 'vault.secrets',
        'private.label_noise')$$,
  'no bank, session, transaction or shared expense of theirs is left'
);
select is(
  (select array_agg(s.kind::text) from public.space_members m
   join public.spaces s on s.id = m.space_id
   where m.user_id = 'a11ce000-0000-0000-0000-000000000001'),
  array['personal'],
  'they left the shared spaces'
);

create temporary table prepared_rows on commit drop as
select * from pg_temp.all_rows();
select lives_ok(
  $$select public.prepare_account_deletion(
    'a11ce000-0000-0000-0000-000000000001')$$,
  'an interrupted deletion starts again'
);
select is_empty(
  $$(select * from pg_temp.all_rows() except select * from pg_temp.prepared_rows)
    union all
    (select * from pg_temp.prepared_rows except select * from pg_temp.all_rows())$$,
  'and finds nothing more to do'
);

-- ---------------------------------------------------------------------------
-- Deleting the user
-- ---------------------------------------------------------------------------

select lives_ok(
  $$delete from auth.users
    where id = 'a11ce000-0000-0000-0000-000000000001'$$,
  'nothing blocks the deletion'
);
create temporary table after_rows on commit drop as
select * from pg_temp.all_rows();
select is_empty(
  $$select name, content from pg_temp.after_rows
    where pg_temp.is_of_alice(content)$$,
  'nothing of theirs is left in any table'
);
select lives_ok(
  $$select public.prepare_account_deletion(
    'a11ce000-0000-0000-0000-000000000001')$$,
  'preparing it once more is harmless'
);

-- ---------------------------------------------------------------------------
-- What the others have
-- ---------------------------------------------------------------------------

-- Bob's bank feeds the joint account itself, the shares are those checked
-- below (and those of the closed space), Bob owns Home, their request is
-- applied; the words of the bank are measured again.
select results_eq(
  $$select b.name, count(*)
    from pg_temp.before_rows b
    where not pg_temp.is_of_alice(b.content)
      and b.content::text !~ '50000000-0000-0000-0000-000000000004'
      and not exists (
        select 1 from pg_temp.after_rows a
        where a.name = b.name and a.content = b.content
      )
    group by 1 order by 1$$,
  $$values
    ('private.label_reference_lines', 1::bigint),
    ('public.account_sources', 1),
    ('public.shared_expense_shares', 4),
    ('public.space_members', 1),
    ('public.space_requests', 1)$$,
  'nothing else of the others changed'
);
select results_eq(
  $$select b.name, count(*)
    from pg_temp.before_rows b
    where '50000000-0000-0000-0000-000000000001'
        in (b.content ->> 'space_id', b.content ->> 'owner_space_id')
      and b.content ? 'id' and not b.content ? 'user_id'
      and not exists (
        select 1 from pg_temp.after_rows a
        where a.name = b.name and a.content -> 'id' = b.content -> 'id'
      )
    group by 1 order by 1$$,
  $$values
    ('public.accounts', 1::bigint),
    ('public.settlements', 1),
    ('public.transaction_splits', 2)$$,
  'Home only loses the account Alice fed, what Alice paid and was paid back'
);
select results_eq(
  $$select a.name, c.owner_id, count(t.id)
    from public.accounts a
    join public.bank_connections c on c.id = a.connection_id
    left join public.transactions t on t.account_id = a.id
    where a.owner_space_id = '50000000-0000-0000-0000-000000000001'
    group by 1, 2 order by 1$$,
  $$values
    ('Holidays', '22222222-2222-2222-2222-222222222222'::uuid, 0::bigint),
    ('Joint', '22222222-2222-2222-2222-222222222222', 2)$$,
  'the joint accounts stay, fed by Bob'
);
select results_eq(
  $$select s.name, p.display_name, m.role::text
    from public.space_members m
    join public.spaces s on s.id = m.space_id and s.kind = 'shared'
    join public.profiles p on p.id = m.user_id
    order by 1, 2$$,
  $$values
    ('Home', 'Bob', 'owner'), ('Home', 'Carol', 'member'),
    ('Ski', 'Bob', 'owner'), ('Ski', 'Carol', 'member'),
    ('Trip', 'Bob', 'owner'), ('Trip', 'Carol', 'member')$$,
  'Home has a new owner, and the space nobody is left in is closed'
);
select results_eq(
  $$select r.kind::text, r.status::text, r.created_by,
      r.payload -> 'amount_cents',
      coalesce(r.payload -> 'split', r.payload -> 'shares'),
      coalesce(r.previous -> 'split', r.previous -> 'shares')
    from public.space_requests r order by 1, 2, 4, 5$$,
  $$values
    ('budget', 'applied', '22222222-2222-2222-2222-222222222222'::uuid,
      '7000'::jsonb, null::jsonb, null::jsonb),
    ('budget', 'applied', null, '50000', null, null),
    ('budget', 'pending', '44444444-4444-4444-4444-444444444444', '9000',
      null, null),
    ('budget', 'pending', null, '60000', null, null),
    ('contribution_plan', 'applied', '22222222-2222-2222-2222-222222222222',
      null, '{"22222222-2222-2222-2222-222222222222": 30000,
        "44444444-4444-4444-4444-444444444444": 20000}',
      '{"22222222-2222-2222-2222-222222222222": 45000}'),
    ('expense_split', 'applied', null, null, 'null', 'null'),
    ('expense_split', 'applied', '22222222-2222-2222-2222-222222222222',
      null, '{"22222222-2222-2222-2222-222222222222": 30,
        "44444444-4444-4444-4444-444444444444": 20}', 'null')$$,
  'what waited for Alice applies, the rest of the history stays'
);
select results_eq(
  $$select p.need_cents, p.shares from public.contribution_plans p
    order by p.valid_from$$,
  $$values
    (90000::bigint, '{"22222222-2222-2222-2222-222222222222": 45000}'::jsonb),
    (100000, '{"22222222-2222-2222-2222-222222222222": 30000,
      "44444444-4444-4444-4444-444444444444": 20000}')$$,
  'the contributions of the others stay what they were'
);
select results_eq(
  $$select t.raw_label, c.user_id, c.source::text
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id$$,
  $$values ('MONTHLY TRANSFER', null::uuid, 'manual')$$,
  'what Alice paid to the joint account stays, unnamed'
);
select is(
  (select s.expense_split from public.spaces s where s.name = 'Home'),
  '{"22222222-2222-2222-2222-222222222222": 30,
    "44444444-4444-4444-4444-444444444444": 20}'::jsonb,
  'the default split no longer names Alice'
);
select results_eq(
  $$select p.display_name, n.payload ->> 'author_name',
      r.payload ->> 'amount_cents'
    from public.notifications n
    join public.profiles p on p.id = n.user_id
    join public.space_requests r on r.id = n.request_id
    where n.kind = 'change_request' order by 1, 3$$,
  $$values
    ('Bob', null, '60000'), ('Bob', 'Carol', '9000'),
    ('Carol', null, '60000')$$,
  'the request Alice left is still theirs to answer, unnamed'
);

-- ---------------------------------------------------------------------------
-- What the others owe each other
-- ---------------------------------------------------------------------------

select results_eq(
  $$select * from pg_temp.balances('Home')$$,
  $$values ('Bob', 3000::bigint), ('Carol', -3000)$$,
  'Carol still owes Bob what the plan said'
);
select results_eq(
  $$select * from pg_temp.accounts_of('Home')$$,
  $$values
    ('RESTAURANT', 'Bob', -5000::bigint), ('RESTAURANT', 'Carol', -4000),
    ('TAXI', 'Bob', -1000), ('TAXI', 'Carol', -2000)$$,
  'who paid takes the shares of who is gone first'
);
select is_empty(
  $$select * from pg_temp.balances('Trip')
    union all select * from pg_temp.balances('Ski')$$,
  'who was even stays even'
);
select results_eq(
  $$select * from pg_temp.accounts_of('Trip')$$,
  $$values
    ('MUSEUM', 'Carol', -1000::bigint),
    ('TRAIN', 'Bob', -3000), ('TRAIN', 'Carol', -3000),
    ('to Carol', 'Bob', 3000)$$,
  'who already paid back the share of who is gone has it'
);
select results_eq(
  $$select * from pg_temp.accounts_of('Ski')$$,
  $$values
    ('FONDUE', 'Bob', -1000::bigint), ('FONDUE', 'Carol', -1000),
    ('to Carol', 'Bob', 1000)$$,
  'who paid a debt to who is gone paid the next one'
);
select is_empty(
  $$select e.transaction_id from public.shared_expenses e
    where e.amount_cents is distinct from (
      select sum(s.amount_cents) from public.shared_expense_shares s
      where s.transaction_id = e.transaction_id)$$,
  'the shares of an expense add up to it'
);
select is_empty(
  $$select t.raw_label from public.transactions t
    where t.amount_cents is distinct from (
      select sum(s.amount_cents) from public.transaction_splits s
      where s.transaction_id = t.id)$$,
  'the parts of a transaction add up to it'
);
select results_eq(
  $$select s.personal_owner_id
    from public.transactions t
    join public.transaction_splits x on x.transaction_id = t.id
    join public.spaces s on s.id = x.space_id
    where t.raw_label = 'CLUB FEE'$$,
  $$values ('22222222-2222-2222-2222-222222222222'::uuid)$$,
  'the expense of the closed space is Bob''s again'
);

-- ---------------------------------------------------------------------------
-- The last ones
-- ---------------------------------------------------------------------------

select lives_ok(
  $$select public.prepare_account_deletion(p.id) from public.profiles p$$,
  'the others go too'
);
delete from auth.users;
select results_eq(
  $$select distinct name from pg_temp.all_rows()
    where name <> 'vault.secrets'$$,
  $$values ('private.default_categories')$$,
  'nothing is left when nobody is'
);

select * from finish();
rollback;
