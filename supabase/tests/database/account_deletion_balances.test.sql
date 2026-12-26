-- Deleting an account (milestone 8): what the others owe each other.
--
-- Random spaces of two to five members, with expenses, refunds, debts paid
-- or not, and two currencies. One member of each goes: the others must end
-- with the balances they would have if that member had settled up first.
-- Every draw must pass, the seed only makes a failure easy to reproduce.
begin;

create extension if not exists pgtap with schema extensions;

select plan(10);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------

select setseed(0.42);

-- Who goes takes part in everything, only pays, only has shares, or is only
-- in settlements.
create temporary table draws on commit drop as
select n, md5('space ' || n)::uuid as space_id,
  2 + n % 4 as members,
  md5(format('user %s of %s', 1 + n % (2 + n % 4), n))::uuid as gone,
  (array['any', 'pays', 'shares', 'settles'])[1 + n / 4 % 4] as part
from generate_series(0, 31) n;

create temporary table people on commit drop as
select d.n, d.space_id, m, x.id,
  x.id <> d.gone or d.part in ('any', 'pays') as pays,
  x.id <> d.gone or d.part in ('any', 'shares') as has_shares,
  x.id <> d.gone or d.part in ('any', 'settles') as settles
from pg_temp.draws d
cross join lateral generate_series(1, d.members) m
cross join lateral (
  select md5(format('user %s of %s', m, d.n))::uuid as id
) x;

insert into auth.users (id, email)
select p.id, p.id || '@example.com' from pg_temp.people p;
insert into public.spaces (id, kind, name, shared_expense_mode)
select d.space_id, 'shared', 'Space ' || d.n, 'common_balanced'
from pg_temp.draws d;
insert into public.space_members (space_id, user_id, role)
select p.space_id, p.id,
  case when p.m = 1 then 'owner' else 'member' end::public.space_role
from pg_temp.people p;
insert into public.bank_connections (id, owner_id, provider,
  institution_name, institution_country, consent_expires_at)
select p.id, p.id, 'enable_banking', 'Bank', 'FR', now() + interval '90 days'
from pg_temp.people p;
insert into public.accounts (id, owner_space_id, connection_id,
  provider_account_ref, kind, name, institution_name, currency)
select p.id, s.id, p.id, p.id::text, 'checking', 'Main', 'Bank', 'EUR'
from pg_temp.people p
join public.spaces s on s.personal_owner_id = p.id;

-- One to six expenses a space, some of them refunds, one in eight left out
-- of the balances.
create temporary table expenses on commit drop as
select gen_random_uuid() as id, d.space_id, d.n, k, p.id as payer_id,
  (case when random() < 0.2 then 1 else -1 end
    * (1 + floor(random() * 10000)))::bigint as amount_cents,
  case when random() < 0.7 then 'EUR' else 'USD' end as currency,
  random() < 0.875 as balanced
from pg_temp.draws d
cross join lateral generate_series(1, 1 + d.n % 6) k
cross join lateral (
  select p.id from pg_temp.people p
  where p.n = d.n and p.pays and k > 0
  order by random() limit 1
) p;
insert into public.transactions (id, account_id, fingerprint, booked_at,
  amount_cents, currency, raw_label, status)
select e.id, e.payer_id, e.id::text, current_date - e.k, e.amount_cents,
  e.currency, 'EXPENSE', 'booked'
from pg_temp.expenses e;
insert into public.shared_expenses (transaction_id, space_id, payer_id,
  amount_cents, balanced)
select e.id, e.space_id, e.payer_id, e.amount_cents, e.balanced
from pg_temp.expenses e;

-- Shares of any size, for some of the members.
create temporary table weights on commit drop as
select e.id, p.id as user_id, random() as weight
from pg_temp.expenses e
join pg_temp.people p on p.n = e.n and p.has_shares;
delete from pg_temp.weights w
where w.weight < 0.3 and w.weight < (
  select max(o.weight) from pg_temp.weights o where o.id = w.id
);
insert into public.shared_expense_shares
  (transaction_id, user_id, amount_cents)
select w.id, w.user_id,
  round(e.amount_cents * sum(w.weight) over upto / sum(w.weight) over whole)
    - round(e.amount_cents
      * (sum(w.weight) over upto - w.weight) / sum(w.weight) over whole)
from pg_temp.weights w
join pg_temp.expenses e on e.id = w.id
window whole as (partition by w.id),
  upto as (partition by w.id order by w.user_id);

-- Some spaces settled up, in others anyone paid anything to anyone.
insert into public.settlements (space_id, from_user, to_user, amount_cents,
  currency)
select d.space_id, p.from_user, p.to_user, p.amount_cents, p.currency
from pg_temp.draws d
cross join lateral private.settle_plan(d.space_id) p
where d.part = 'any' and d.n % 3 = 0
union all
select f.space_id, f.id, t.id, 1 + floor(random() * 5000), 'EUR'
from pg_temp.people f
join pg_temp.people t on t.n = f.n and t.id <> f.id
join pg_temp.draws d on d.n = f.n
where f.settles and t.settles and random() < 0.6
  and (d.part = 'settles' or d.n % 3 = 1);

create temporary table shares_before on commit drop as
select * from public.shared_expense_shares;
create temporary table settlements_before on commit drop as
select * from public.settlements;

select is_empty(
  $$select e.transaction_id from public.shared_expenses e
    where e.amount_cents is distinct from (
      select sum(s.amount_cents) from public.shared_expense_shares s
      where s.transaction_id = e.transaction_id)$$,
  'the shares drawn add up to their expense'
);

-- What the others owe once the member who goes settled up.
create temporary table expected on commit drop as
select d.space_id, x.currency, x.user_id, sum(x.cents)::bigint as net_cents
from pg_temp.draws d
cross join lateral (
  select n.currency, n.user_id, n.net_cents
  from private.space_nets(d.space_id) n
  union all
  select p.currency, p.from_user, p.amount_cents
  from private.settle_plan(d.space_id) p where p.to_user = d.gone
  union all
  select p.currency, p.to_user, -p.amount_cents
  from private.settle_plan(d.space_id) p where p.from_user = d.gone
) x (currency, user_id, cents)
where x.user_id <> d.gone
group by 1, 2, 3
having sum(x.cents) <> 0;

-- ---------------------------------------------------------------------------
-- One member of each space goes
-- ---------------------------------------------------------------------------

select lives_ok(
  $$select public.prepare_account_deletion(d.gone) from pg_temp.draws d$$,
  'an account is prepared for its deletion whatever its balance'
);
delete from auth.users u using pg_temp.draws d where u.id = d.gone;

select is_empty(
  $$with actual as (
      select d.space_id, n.currency, n.user_id, n.net_cents
      from pg_temp.draws d cross join lateral private.space_nets(d.space_id) n
    )
    (table pg_temp.expected except table actual)
    union all
    (table actual except table pg_temp.expected)$$,
  'the others owe what they would if the member had settled up'
);
select is_empty(
  $$select e.transaction_id from public.shared_expenses e
    where e.amount_cents is distinct from (
      select sum(s.amount_cents) from public.shared_expense_shares s
      where s.transaction_id = e.transaction_id)$$,
  'the shares of an expense still add up to it'
);
select results_eq(
  $$select count(*) from public.shared_expenses$$,
  $$select count(*) from pg_temp.expenses e
    join pg_temp.draws d on d.n = e.n and d.gone <> e.payer_id$$,
  'every expense paid by another stays'
);
select is_empty(
  $$select b.id from pg_temp.settlements_before b
    join pg_temp.draws d on d.space_id = b.space_id
      and d.gone not in (b.from_user, b.to_user)
    where not exists (
      select 1 from public.settlements s
      where (s.id, s.from_user, s.to_user, s.amount_cents)
        = (b.id, b.from_user, b.to_user, b.amount_cents)
    )$$,
  'the settlements between the others stay'
);
select is_empty(
  $$select s.transaction_id, s.user_id
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
      and not e.balanced and e.payer_id <> s.user_id
    left join pg_temp.shares_before b
      on b.transaction_id = s.transaction_id and b.user_id = s.user_id
    where b.amount_cents is distinct from s.amount_cents$$,
  'who paid bears the share when it counts in no balance'
);
select is_empty(
  $$select s.id from public.settlements s
    join pg_temp.draws d on d.space_id = s.space_id and d.members = 2$$,
  'no payment is left when there is nobody else'
);

-- The draws are worth something: both ways to keep a balance were needed.
select isnt_empty(
  $$select s.id from public.settlements s
    where s.id not in (select b.id from pg_temp.settlements_before b)$$,
  'some balances needed a settlement between two others'
);
select isnt_empty(
  $$select s.transaction_id
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
      and e.payer_id <> s.user_id
    left join pg_temp.shares_before b
      on b.transaction_id = s.transaction_id and b.user_id = s.user_id
    where b.amount_cents is distinct from s.amount_cents$$,
  'and some a share borne by who did not pay'
);

select * from finish();
rollback;
