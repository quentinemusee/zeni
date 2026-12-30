// Checks what a migration does to the rows that were there before it, which a
// pgTAP file cannot: it only sees the database once everything is applied.
//
//   node supabase/tests/local/backfill.mjs
//
// Each case stops before its migration, writes rows, applies what is left,
// and compares what a query answers.

import { createSupabase, runScript } from "./supabase.mjs";
import { migrate } from "./run.mjs";

const CURRENCIES = "20270101100000_currencies.sql";
const TRANSFERS = "20270103100000_private_matches.sql";

const user = (n) => n.toString(16).repeat(8) + "-1111-1111-1111-111111111111";

/** One user by case, so that each has a personal space of their own. */
const PEOPLE = [
  "nothing", // two accounts in CHF, one in EUR, nothing planned
  "goal", // the same, with a goal and a provision in EUR
  "budget", // the same, with a budget in EUR
  "contribution", // the same, with contributions in EUR, stopped since
  "mixed", // two plans in EUR and one in CHF, which most accounts have
  "even", // a plan in each of the two currencies
  "empty", // no account, no plan
  "savings", // the same accounts, with a project on a savings account in EUR
  "alone", // a project in USD, whose account is gone, and nothing else
  "beside", // the same, with a budget in EUR
];

const BEFORE = `
insert into auth.users (id, email, raw_user_meta_data) values
  ${
  PEOPLE.map((name, n) => `('${user(n + 1)}', '${name}@example.com', '{}')`)
    .join(",\n  ")
};

create temp table home as
select split_part(u.email, '@', 1) as name, s.id
from auth.users u join public.spaces s on s.personal_owner_id = u.id;

insert into public.accounts (owner_space_id, kind, name, currency)
select h.id, 'checking', a.name, a.currency
from home h
cross join (values ('One', 'CHF'), ('Two', 'CHF'), ('Three', 'EUR'))
  as a (name, currency)
where h.name <> 'empty';

insert into public.savings_goals (space_id, kind, target_cents, currency)
select h.id, 'monthly', 30000, 'EUR' from home h
where h.name in ('goal', 'mixed', 'even');

insert into public.provisions
  (space_id, name, amount_cents, currency, starts_on)
select h.id, 'Insurance', 120000,
  case h.name when 'even' then 'CHF' else 'EUR' end, '2026-10-01'
from home h where h.name in ('goal', 'mixed', 'even');

insert into public.budgets (space_id, category_id, currency)
select h.id, null, case h.name when 'mixed' then 'CHF' else 'EUR' end
from home h where h.name in ('budget', 'mixed', 'beside');

insert into public.contribution_plans
  (space_id, valid_from, mode, need_cents, computed_cents, currency, due_day,
   shares)
select h.id, '2026-10-01', 'equal', 100000, 0, 'EUR', 5, '{}'
from home h where h.name = 'contribution';
insert into public.contribution_plans (space_id, valid_from)
select h.id, '2026-12-01' from home h where h.name = 'contribution';

with followed as (
  insert into public.accounts (owner_space_id, kind, name, currency)
  select h.id, 'savings', 'Booklet', 'EUR' from home h
  where h.name = 'savings'
  returning id, owner_space_id
)
insert into public.savings_goals
  (space_id, kind, name, target_cents, currency, due_on, account_id)
select f.owner_space_id, 'project', 'Boat', 500000, 'EUR', '2028-01-01', f.id
from followed f;

insert into public.savings_goals
  (space_id, kind, name, target_cents, currency, due_on)
select h.id, 'project', 'Boat', 500000, 'USD', '2028-01-01' from home h
where h.name in ('alone', 'beside');
`;

const AFTER = `
select h.name, s.main_currency, s.main_currency_chosen, coalesce((
    select string_agg(concat(x.kind, ' ', x.currency), ', ' order by x.kind)
    from (
      select 'budget' as kind, b.currency from public.budgets b
      where b.space_id = h.id
      union all
      select 'contribution', c.currency from public.contribution_plans c
      where c.space_id = h.id and c.mode is not null
      union all
      select g.kind::text, g.currency from public.savings_goals g
      where g.space_id = h.id
      union all
      select 'provision', p.currency from public.provisions p
      where p.space_id = h.id
    ) x
  ), '') as plans
from home h join public.spaces s on s.id = h.id
`;

const EXPECTED = {
  nothing: ["CHF", ""],
  goal: ["EUR", "monthly EUR, provision EUR"],
  budget: ["EUR", "budget EUR"],
  contribution: ["EUR", "contribution EUR"],
  mixed: ["EUR", "budget EUR, monthly EUR, provision EUR"],
  even: ["CHF", "monthly CHF, provision CHF"],
  empty: ["EUR", ""],
  savings: ["CHF", "project EUR"],
  alone: ["CHF", "project USD"],
  beside: ["EUR", "budget EUR, project USD"],
};

/** Two settlements of one space: one recognized from a transfer. */
const SETTLED = `
insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.transactions
  (id, account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
   status)
select '70000000-0000-0000-0000-000000000001', a.id, 'f', '2026-12-01', -500,
  a.currency, 'VIR', 'booked'
from public.accounts a limit 1;
insert into public.settlements
  (space_id, from_user, to_user, amount_cents, currency, transaction_id)
values
  ('50000000-0000-0000-0000-000000000001', '${user(1)}', '${user(2)}', 500,
   'EUR', '70000000-0000-0000-0000-000000000001'),
  ('50000000-0000-0000-0000-000000000001', '${user(1)}', '${user(2)}', 600,
   'EUR', null);
`;

const db = await createSupabase();
await migrate(db, (name) => name < CURRENCIES);
await runScript(db, BEFORE);
await migrate(db, (name) => name >= CURRENCIES && name < TRANSFERS);
await runScript(db, SETTLED);
await migrate(db, (name) => name >= TRANSFERS);

const { rows } = await db.query(AFTER);
let failed = 0;
for (const { name, main_currency, main_currency_chosen, plans } of rows) {
  const [currency, planned] = EXPECTED[name];
  const passed = main_currency === currency && plans === planned &&
    main_currency_chosen === false;
  if (!passed) failed++;
  console.log(
    `${passed ? "ok    " : "FAILED"} ${name}: ${main_currency}, "${plans}"` +
      (passed ? "" : ` instead of ${currency}, "${planned}"`),
  );
}

const settled = (await db.query(`
  select s.amount_cents::integer as cents, x.transaction_id
  from public.settlements s
  left join public.settlement_transfers x on x.settlement_id = s.id
  order by 1`)).rows;
const moved = JSON.stringify(settled) === JSON.stringify([
  { cents: 500, transaction_id: "70000000-0000-0000-0000-000000000001" },
  { cents: 600, transaction_id: null },
]);
if (!moved) failed++;
console.log(`${moved ? "ok    " : "FAILED"} settlements keep their transfer`);

await db.close();
console.log(`${rows.length + 1} cases, ${failed} failed`);
if (failed > 0 || rows.length !== PEOPLE.length) process.exitCode = 1;
