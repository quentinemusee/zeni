// Times what the app reads at every refresh, on a database the size of a
// real one: two users, a personal and a shared space, 7 accounts and about
// 4 000 transactions over 26 months, with parts, transfers, card lines that
// repeat a line, shared expenses and provisions. The queries run as role
// `authenticated` with the JWT claims of one user, so row level security is
// paid for.
//
//   node supabase/tests/local/bench.mjs                    every migration
//   node supabase/tests/local/bench.mjs --before 20261231120000
//                                   only the migrations before that one
//   node supabase/tests/local/bench.mjs --runs 1 --only month
//   node supabase/tests/local/bench.mjs --rows after.json
//                                   also writes what every query answers to
//                                   each of the two members, to compare two
//                                   versions of the database (same day)
//
// PGlite is several times slower than a real server: read the figures as an
// order of magnitude, and against one another. `authenticated` gets 8 s per
// statement on Supabase.

import { readdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

import { connectAs, createSupabase, runScript } from "./supabase.mjs";

const MIGRATIONS = fileURLToPath(new URL("../../migrations", import.meta.url));

const ALICE = "11111111-1111-1111-1111-111111111111";
const BOB = "22222222-2222-2222-2222-222222222222";
const HOME = "50000000-0000-0000-0000-000000000001";

// The accounts: Alice's Main (shown in full to Home), Dollars, Card (shown in
// full), Savings (balance shown); Bob's Main (shown in full) and Savings; the
// common account of Home. `lines` are the ordinary transactions; the
// transfers and the recurring ones come on top.
const SEED = `
insert into auth.users (id, email, raw_user_meta_data)
values
  ('${ALICE}', 'alice@example.com', '{"full_name": "Alice"}'),
  ('${BOB}', 'bob@example.com', '{"full_name": "Bob"}');

insert into public.spaces (id, kind, name) values ('${HOME}', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role, trust_all, joined_at)
values
  ('${HOME}', '${ALICE}', 'owner', false, now() - interval '2 days'),
  ('${HOME}', '${BOB}', 'member', true, now() - interval '1 day');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('c1000000-0000-0000-0000-000000000000', '${ALICE}', 'enable_banking',
   'Bank A', 'FR', now() + interval '180 days'),
  ('c2000000-0000-0000-0000-000000000000', '${BOB}', 'enable_banking',
   'Bank B', 'FR', now() + interval '180 days');

create table bench_accounts (
  no integer primary key,
  id uuid not null,
  space_id uuid not null,
  kind text not null,
  currency text not null,
  is_card boolean not null,
  lines integer not null
);
insert into bench_accounts
select v.no,
  ('a0000000-0000-0000-0000-00000000000' || v.no)::uuid,
  coalesce(
    (select s.id from public.spaces s where s.personal_owner_id = v.owner::uuid),
    '${HOME}'),
  v.kind, v.currency, v.is_card, v.lines
from (values
  (1, '${ALICE}', 'checking', 'EUR', false, 1500),
  (2, '${ALICE}', 'checking', 'USD', false, 350),
  (3, '${ALICE}', 'checking', 'EUR', true, 400),
  (4, '${ALICE}', 'savings', 'EUR', false, 0),
  (5, '${BOB}', 'checking', 'EUR', false, 700),
  (6, '${BOB}', 'savings', 'EUR', false, 0),
  (7, null, 'checking', 'EUR', false, 300)
) as v (no, owner, kind, currency, is_card, lines);

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, balance_cents, is_card)
select b.id, b.space_id,
  case when b.no in (5, 6) then 'c2000000-0000-0000-0000-000000000000'
    else 'c1000000-0000-0000-0000-000000000000' end::uuid,
  'ref-' || b.no, b.kind::public.account_kind, 'Account ' || b.no, b.currency,
  100000 * b.no, b.is_card
from bench_accounts b;

insert into public.account_visibilities (account_id, space_id, level)
values
  ('a0000000-0000-0000-0000-000000000001', '${HOME}', 'full'),
  ('a0000000-0000-0000-0000-000000000003', '${HOME}', 'full'),
  ('a0000000-0000-0000-0000-000000000004', '${HOME}', 'balance'),
  ('a0000000-0000-0000-0000-000000000005', '${HOME}', 'full');

-- kind: line, card (a card line that repeats line n of Main), out / in (the
-- legs of a transfer to savings), monthly (a recurring debit).
create table bench_lines (
  id uuid primary key,
  account_no integer not null,
  n integer not null,
  kind text not null,
  booked_at date not null,
  amount_cents bigint not null,
  signature text,
  pair uuid,
  mirror uuid
);

insert into bench_lines
select
  ('b000000' || b.no || '-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  b.no, n,
  case when b.is_card and n <= 200 then 'card' else 'line' end,
  current_date - (n * 790 / b.lines),
  case
    when b.is_card and n <= 200 then -(100 + (n * 5 * 7919) % 20000)
    when n % 25 = 0 then 250000
    when n % 40 = 7 then 1500 + n
    else -(100 + (n * 7919) % 20000)
  end,
  'sig-' || b.no || '-' || (n % 150),
  null,
  case when b.is_card and n <= 200
    then ('b0000001-0000-0000-0000-' || lpad((n * 5)::text, 12, '0'))::uuid end
from bench_accounts b
cross join lateral generate_series(1, b.lines) as n;

-- A transfer to savings every five days, for Alice then for Bob.
insert into bench_lines
select
  ('b00' || leg.tag || '000' || o.checking || '-0000-0000-0000-'
    || lpad(n::text, 12, '0'))::uuid,
  case leg.tag when '1' then o.checking else o.savings end, n,
  case leg.tag when '1' then 'out' else 'in' end,
  current_date - n * 5,
  case leg.tag when '1' then -1 else 1 end * (10000 + n * 100),
  null,
  ('b00' || case leg.tag when '1' then '2' else '1' end || '000' || o.checking
    || '-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  null
from (values (1, 4, 150), (5, 6, 100)) as o (checking, savings, pairs)
cross join lateral generate_series(1, o.pairs) as n
cross join (values ('1'), ('2')) as leg (tag);

-- Eight debits a month on Main, and four on Bob's account.
insert into bench_lines
select
  ('b0300' || lpad(k::text, 2, '0') || o.no || '-0000-0000-0000-'
    || lpad(m::text, 12, '0'))::uuid,
  o.no, m, 'monthly',
  (date_trunc('month', current_date) - make_interval(months => m))::date
    + k * 3,
  -1000 * k, 'monthly-' || o.no || '-' || k, null, null
from (values (1, 8), (5, 4)) as o (no, series)
cross join lateral generate_series(1, o.series) as k
cross join generate_series(0, 26) as m;

insert into public.transactions
  (id, account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   signature, status)
select l.id, b.id, l.id::text, l.booked_at, l.amount_cents, b.currency,
  'LABEL ' || l.kind || ' ' || l.n, l.signature, 'booked'
from bench_lines l
join bench_accounts b on b.no = l.account_no;

update public.transactions t set transfer_pair_id = l.pair
from bench_lines l where l.id = t.id and l.pair is not null;
update public.transactions t set mirror_of = l.mirror
from bench_lines l where l.id = t.id and l.mirror is not null;

-- The categories a space sorts its expenses into, numbered.
create table bench_categories as
select c.space_id, c.id,
  row_number() over (
    partition by c.space_id order by c.name_key, c.name
  ) - 1 as no,
  count(*) over (partition by c.space_id) as of
from public.categories c
where c.system_kind is null and not c.hidden;

-- One line in seven of Main and of Bob's account is an expense shared in
-- Home; one in thirteen of the others is cut in two parts.
create table bench_shared as
select l.id, l.amount_cents,
  case l.account_no when 1 then '${ALICE}' else '${BOB}' end::uuid as payer
from bench_lines l
where l.kind = 'line' and l.account_no in (1, 5) and l.amount_cents < 0
  and l.n % 7 = 1;

insert into public.transaction_splits
  (transaction_id, category_id, amount_cents, space_id, source)
select l.id,
  case
    when l.kind in ('out', 'in') then (
      select c.id from public.categories c
      where c.space_id = b.space_id and c.system_kind = 'transfer')
    when l.amount_cents >= 100000 then (
      select c.id from public.categories c
      where c.space_id = b.space_id and c.system_kind = 'income')
    when l.n % 17 = 3 then (
      select c.id from public.categories c
      where c.space_id = b.space_id and c.system_kind = 'uncategorized')
    else (
      select c.id from bench_categories c
      where c.space_id = b.space_id and c.no = (l.n + part.no) % c.of)
  end,
  case
    when l.n % 13 <> 0 or l.kind <> 'line' then l.amount_cents
    when part.no = 0 then l.amount_cents / 2
    else l.amount_cents - l.amount_cents / 2
  end,
  b.space_id,
  case when l.n % 3 = 0 then 'manual' else 'auto' end::public.split_source
from bench_lines l
join bench_accounts b on b.no = l.account_no
cross join (values (0), (1)) as part (no)
where not exists (select 1 from bench_shared s where s.id = l.id)
  and (part.no = 0 or (l.n % 13 = 0 and l.kind = 'line'));

insert into public.transaction_splits
  (transaction_id, category_id, amount_cents, space_id, source)
select s.id,
  (select c.id from bench_categories c
   where c.space_id = '${HOME}' and c.no = abs(s.amount_cents) % c.of),
  s.amount_cents, '${HOME}', 'manual'
from bench_shared s;
insert into public.shared_expenses
  (transaction_id, space_id, amount_cents, payer_id, balanced)
select s.id, '${HOME}', s.amount_cents, s.payer, true from bench_shared s;
insert into public.shared_expense_shares (transaction_id, user_id, amount_cents)
select s.id, '${ALICE}'::uuid, s.amount_cents / 2 from bench_shared s
union all
select s.id, '${BOB}'::uuid, s.amount_cents - s.amount_cents / 2 from bench_shared s;

-- Provisions, twice a year, in Alice's space and in Home; one occurrence of
-- each of Alice's is paid by a line of Main.
insert into public.provisions
  (id, space_id, name, amount_cents, currency, category_id, starts_on)
select ('d0000000-0000-0000-0000-00000000000' || k)::uuid, sp.id,
  'Provision ' || k, 60000 * k, 'EUR',
  (select c.id from bench_categories c where c.space_id = sp.id and c.no = k),
  (date_trunc('month', current_date) - interval '24 months')::date
from generate_series(1, 6) as k
join public.spaces sp
  on sp.id = case when k <= 4
    then (select b.space_id from bench_accounts b where b.no = 1)
    else '${HOME}' end;
insert into public.provision_due_dates (provision_id, due_month, due_day)
select p.id, d.month, 10
from public.provisions p
cross join (values (3), (9)) as d (month);
insert into public.provision_matches (transaction_id, provision_id, due_on, kind)
select ('b0000001-0000-0000-0000-' || lpad((k * 11)::text, 12, '0'))::uuid,
  ('d0000000-0000-0000-0000-00000000000' || k)::uuid,
  make_date(extract(year from current_date)::integer - 1, 9, 10), 'auto'
from generate_series(1, 4) as k;

-- A budget for the whole month and one for six categories, in both spaces.
insert into public.budgets (id, space_id, category_id, currency)
select gen_random_uuid(), sp.id, c.id, 'EUR'
from (select distinct space_id as id from bench_categories) sp
cross join generate_series(0, 6) as k
left join bench_categories c on c.space_id = sp.id and c.no = k - 1
where sp.id in ('${HOME}', (select b.space_id from bench_accounts b where b.no = 1));
insert into public.budget_versions (budget_id, valid_from, amount_cents, rollover)
select b.id, (date_trunc('month', current_date) - interval '12 months')::date,
  50000, true
from public.budgets b;

drop table bench_lines, bench_shared, bench_categories;
analyze;
`;

/** What the app reads; $space is the space the screens show. */
const QUERIES = [
  ["v_transactions", "select * from public.v_transactions"],
  ["v_budget_flows", "select * from public.v_budget_flows"],
  ["transaction_splits", "select * from public.transaction_splits"],
  ["categories", "select * from public.categories"],
  ["recurring_series", "select * from public.recurring_series($space)"],
  ["month_summary", "select * from public.month_summary($space, current_date)"],
  [
    "month_summaries (25)",
    "select * from public.month_summaries($space, current_date, 25)",
  ],
  ["balance_header", "select * from public.balance_header($space)"],
  [
    "budget_progress",
    "select * from public.budget_progress($space, current_date)",
  ],
];

function readArguments(words) {
  const options = { before: null, runs: 3, rows: null, only: null };
  for (let i = 0; i < words.length; i += 2) {
    const name = words[i].replace(/^--/, "");
    if (!(name in options) || words[i + 1] === undefined) {
      throw new Error(`Unknown argument ${words[i]}`);
    }
    options[name] = name === "runs" ? Number(words[i + 1]) : words[i + 1];
  }
  return options;
}

async function migrate(db, before) {
  await connectAs(db, "postgres");
  const names = (await readdir(MIGRATIONS))
    .filter((name) => name.endsWith(".sql"))
    .filter((name) => before === null || name < before)
    .sort();
  for (const name of names) {
    await db.exec("begin");
    await runScript(db, await readFile(join(MIGRATIONS, name), "utf8"));
    await db.exec("commit");
  }
  return names.at(-1);
}

/**
 * A name for every id the database draws at random (spaces, categories,
 * budgets, parts), so that two databases can be compared.
 */
async function nameIds(db) {
  await connectAs(db, "postgres");
  const { rows } = await db.query(`
    with spaces as (
      select s.id, coalesce(u.email, s.name) as name
      from public.spaces s
      left join auth.users u on u.id = s.personal_owner_id
    ),
    categories as (
      select c.id, s.name || '/' || coalesce(c.name_key, c.name) as name
      from public.categories c join spaces s on s.id = c.space_id
    )
    select id, 'space ' || name as name from spaces
    union all
    select id, 'category ' || name from categories
    union all
    select b.id, 'budget ' || coalesce(c.name, s.name)
    from public.budgets b
    join spaces s on s.id = b.space_id
    left join categories c on c.id = b.category_id
    union all
    select p.id, 'part ' || p.transaction_id || ' ' || c.name || ' '
      || p.amount_cents
    from public.transaction_splits p
    join categories c on c.id = p.category_id`);
  return new Map(rows.map((row) => [row.id, row.name]));
}

/** Rows as text, in an order and with names that do not change by run. */
function describeRows(rows, names) {
  return rows
    .map((row) =>
      JSON.stringify(row, (key, value) =>
        /^(created|updated)_at$/.test(key) ? undefined : names.get(value) ?? value
      )
    )
    .sort();
}

/** The time of one statement run as a user of the app, and its rows. */
async function time(db, user, sql) {
  await connectAs(db, "postgres");
  await db.exec("begin");
  await db.exec(
    `select set_config('request.jwt.claims',
       '{"sub": "${user}", "role": "authenticated"}', true);
     set local role authenticated;`,
  );
  const startedAt = performance.now();
  const { rows } = await db.query(sql);
  const milliseconds = performance.now() - startedAt;
  await db.exec("rollback");
  return { milliseconds, rows };
}

async function main(options) {
  const db = await createSupabase();
  const last = await migrate(db, options.before);
  await runScript(db, SEED);
  const counts = await db.query(
    `select (select count(*) from public.transactions)::int as transactions,
       (select count(*) from public.transaction_splits)::int as splits,
       (select count(*) from public.accounts)::int as accounts,
       (select id from public.spaces where personal_owner_id = '${ALICE}')
         as personal,
       (select id from public.spaces where personal_owner_id = '${BOB}')
         as other`,
  );
  const { transactions, splits, accounts, personal, other } = counts.rows[0];
  console.log(
    `Migrated up to ${last}; ${accounts} accounts, ` +
      `${transactions} transactions, ${splits} parts`,
  );

  for (const [space, id] of [["personal", personal], ["shared", HOME]]) {
    for (const [name, text] of QUERIES) {
      if (space === "shared" && !text.includes("$space")) continue;
      if (options.only !== null && !name.includes(options.only)) continue;
      const sql = text.replace("$space", `'${id}'`);
      const runs = [];
      let rows = 0;
      for (let run = 0; run < options.runs; run++) {
        const result = await time(db, ALICE, sql);
        runs.push(result.milliseconds);
        rows = result.rows.length;
      }
      const milliseconds = Math.round(runs.sort((a, b) => a - b)[runs.length >> 1]);
      const label = text.includes("$space") ? `${name}, ${space}` : name;
      console.log(
        `${label.padEnd(32)} ${String(milliseconds).padStart(8)} ms ` +
          `${String(rows).padStart(6)} rows`,
      );
    }
  }

  if (options.rows !== null) {
    const names = await nameIds(db);
    const answers = {};
    const members = [["alice", ALICE, personal], ["bob", BOB, other]];
    for (const [member, user, own] of members) {
      for (const [space, id] of [["personal", own], ["shared", HOME]]) {
        for (const [name, text] of QUERIES) {
          if (space === "shared" && !text.includes("$space")) continue;
          const { rows } = await time(db, user, text.replace("$space", `'${id}'`));
          answers[`${member}: ${name}, ${space}`] = describeRows(rows, names);
        }
      }
    }
    await writeFile(options.rows, JSON.stringify(answers, null, 1));
    console.log(`Answers written to ${options.rows}`);
  }
  await db.close();
}

try {
  await main(readArguments(process.argv.slice(2)));
} catch (error) {
  console.error(error.message, error.detail ?? "", error.where ?? "");
  process.exitCode = 1;
}
