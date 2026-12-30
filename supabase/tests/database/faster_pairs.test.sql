begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

-- private.pair_lines gives the same pairs as its first version, which looked
-- at every one of them. That version is kept here, word for word.
create function pg_temp.pair_lines_before(
  p_account_id uuid,
  p_lines jsonb,
  p_from_files boolean default false
)
returns table (line integer, transaction_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  first_on date;
  last_on date;
begin
  select min(l.booked_at), max(l.booked_at) into first_on, last_on
  from jsonb_to_recordset(p_lines) as l (booked_at date);
  create temporary table pairs (
    line integer primary key,
    transaction_id uuid not null unique
  ) on commit drop;

  -- The best pairs come first; the next ones that share a line or a
  -- transaction with them are left out.
  insert into pg_temp.pairs
  with lines as (
    select l.line, l.booked_at, l.amount_cents,
      ' ' || public.normalize_label(l.raw_label) || ' ' as label,
      ' ' || nullif(public.normalize_label(l.counterparty), '') || ' ' as name
    from jsonb_to_recordset(p_lines) as l (
      line integer, booked_at date, amount_cents bigint, raw_label text,
      counterparty text
    )
  )
  select l.line, t.id
  from lines l
  join public.transactions t
    on t.account_id = p_account_id
    and t.amount_cents = l.amount_cents
    and t.booked_at between l.booked_at - 4 and l.booked_at + 4
    and (t.import_id is not null or not p_from_files)
  cross join lateral (
    select ' ' || t.normalized_label || ' ' as label,
      ' ' || nullif(t.signature, '') || ' ' as merchant
  ) known
  cross join lateral (
    select coalesce(length(l.label) > 4 and strpos(known.label, l.label) > 0, false)
      or coalesce(strpos(l.label, known.merchant) > 0, false)
      or coalesce(strpos(known.label, l.name) > 0, false) as alike
  ) labels
  where labels.alike or t.booked_at between first_on and last_on
  order by not labels.alike, abs(t.booked_at - l.booked_at), l.line,
    t.booked_at, t.id
  on conflict do nothing;

  return query select x.line, x.transaction_id from pg_temp.pairs x;
  drop table pg_temp.pairs;
end;
$$;

insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com');

insert into public.accounts (id, owner_space_id, kind, name, currency)
select 'a0000000-0000-0000-0000-000000000001', s.id, 'checking', 'Main', 'EUR'
from public.spaces s
where s.personal_owner_id = '11111111-1111-1111-1111-111111111111';

insert into public.account_imports
  (id, account_id, first_on, last_on, added_count, counted_until,
   old_balance_cents)
values ('e0000000-0000-0000-0000-000000000001',
  'a0000000-0000-0000-0000-000000000001', '2026-06-01', '2026-06-30', 1,
  '2026-06-30', 0);

-- Labels made of a few words, so that many hold one another: whole words,
-- parts of words, one alone, none.
create function pg_temp.words(p_most integer)
returns text
language sql
volatile
as $$
  select coalesce(string_agg(
    (array['CB', 'CARREFOUR', 'CARRE', 'MARTIN', 'VIR', 'A', 'PAUL', 'EDF',
      'PAULINE', '12/04', 'SNCF'])[1 + floor(random() * 11)::integer], ' '), '')
  from generate_series(1, floor(random() * (p_most + 1))::integer);
$$;

-- An account and a file drawn at random p_draws times, and the draws for
-- which the two versions differ.
create function pg_temp.differences(
  p_draws integer,
  p_known integer,
  p_lines integer,
  p_amounts integer,
  p_days integer,
  p_from_files boolean
)
returns table (draw integer, kept bigint)
language plpgsql
as $$
declare
  lines jsonb;
  before text;
  after text;
begin
  for draw in 1..p_draws loop
    delete from public.transactions;
    insert into public.transactions
      (account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
       signature, import_id, status)
    select 'a0000000-0000-0000-0000-000000000001', 'f' || i,
      date '2026-06-01' + floor(random() * p_days)::integer,
      -1 - floor(random() * p_amounts)::integer, 'EUR', pg_temp.words(4),
      case when random() < 0.7 then pg_temp.words(2) end,
      case when random() < 0.6
        then 'e0000000-0000-0000-0000-000000000001'::uuid end,
      'booked'
    from generate_series(1, p_known) i;
    select jsonb_agg(jsonb_build_object(
      'line', i * 3,
      'booked_at', date '2026-06-03' + floor(random() * p_days)::integer,
      'amount_cents', -1 - floor(random() * p_amounts)::integer,
      'raw_label', case when random() < 0.95 then pg_temp.words(3) end,
      'counterparty', case when random() < 0.4 then pg_temp.words(1) end
    ) order by random())
    into lines
    from generate_series(1, p_lines) i;

    select string_agg(x::text, ' ' order by x.line), count(*)
    into before, kept
    from pg_temp.pair_lines_before(
      'a0000000-0000-0000-0000-000000000001', lines, p_from_files) x;
    select string_agg(x::text, ' ' order by x.line) into after
    from private.pair_lines(
      'a0000000-0000-0000-0000-000000000001', lines, p_from_files) x;
    if before is distinct from after then
      return next;
    end if;
  end loop;
end;
$$;

select setseed(0.5);

select is_empty(
  'select * from pg_temp.differences(40, 12, 10, 2, 6, false)',
  'a few lines that compete for the same transactions'
);
select is_empty(
  'select * from pg_temp.differences(10, 60, 60, 3, 12, false)',
  'many lines of the same few amounts'
);
select is_empty(
  'select * from pg_temp.differences(10, 60, 60, 3, 12, true)',
  'only the transactions of a file'
);
select is_empty(
  'select * from pg_temp.differences(1, 300, 300, 1, 20, false)',
  'one amount for all'
);
select is_empty(
  'select * from pg_temp.differences(10, 40, 30, 20, 40, false)',
  'few pairs to find'
);

-- The draws do find pairs, with look-alikes and without.
delete from public.transactions;
insert into public.transactions
  (account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
values
  ('a0000000-0000-0000-0000-000000000001', '1', '2026-06-01', -1, 'EUR',
   'EDF', 'booked'),
  ('a0000000-0000-0000-0000-000000000001', '2', '2026-06-01', -1, 'EUR',
   'CB SNCF PARIS', 'booked');
select results_eq(
  $$select p.line, t.raw_label
    from private.pair_lines('a0000000-0000-0000-0000-000000000001',
      '[{"line": 1, "booked_at": "2026-06-01", "amount_cents": -1,
         "raw_label": "ACHAT"},
        {"line": 2, "booked_at": "2026-06-03", "amount_cents": -1,
         "raw_label": "SNCF"}]') p
    join public.transactions t on t.id = p.transaction_id
    order by p.line$$,
  $$values (1, 'EDF'), (2, 'CB SNCF PARIS')$$,
  'a look-alike two days away comes before another label of the same day'
);

-- 4,000 lines of the same day and amount: 16 million pairs before.
delete from public.transactions;
insert into public.transactions
  (account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
select 'a0000000-0000-0000-0000-000000000001', 'f' || i, '2026-06-01', -1,
  'EUR', 'CB CARREFOUR', 'booked'
from generate_series(1, 4000) i;
set local statement_timeout = '8s';
select is(
  (select count(*) from private.pair_lines(
    'a0000000-0000-0000-0000-000000000001',
    (select jsonb_agg(jsonb_build_object('line', i, 'booked_at', '2026-06-01',
        'amount_cents', -1, 'raw_label', 'CB CARREFOUR'))
      from generate_series(1, 4000) i))),
  4000::bigint,
  'a file of identical lines is paired in the time a client gets'
);

select * from finish();
rollback;
