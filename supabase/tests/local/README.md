# Local pgTAP runner

Runs the tests of `supabase/tests/database/` on a machine without Docker, in
about fifteen seconds. CI keeps running them on the real Supabase image
(`supabase db start` + `supabase test db`); this is the quick check before
pushing.

```sh
npm ci --prefix supabase/tests/local            # once
node supabase/tests/local/run.mjs               # every test file
node supabase/tests/local/run.mjs budgets shar  # files whose name contains a word
```

`supabase.mjs` builds the database: [PGlite](https://pglite.dev) (Postgres 17
in WebAssembly) with the roles, memberships and default privileges of Supabase,
so `postgres` is not a superuser here either. pgTAP and pgcrypto are the real
extensions; `pg_cron`, `pg_net`, Vault and the `auth` schema are stubs with the
same tables and functions, listed at the top of the file. Nothing is scheduled
and nothing is sent: a test can look at `cron.job` and at
`net.http_request_queue`.

PGlite is pinned to 0.4.x, the last version built on Postgres 17
(`major_version` in `supabase/config.jsonc`).

`backfill.mjs` checks what a migration does to the rows that were there before
it: it applies the migrations before it, writes rows, applies the rest and looks
at what became of them. A pgTAP file cannot, it only sees the database once
everything is applied; CI does not run it either, so run it after a change of a
migration that rewrites rows.

`bench.mjs` times what the app reads at every refresh, on a database the size
of a real one, as a signed-in member (its header lists the options). Run it
after a change of a policy, of a view or of a figure: `authenticated` gets 8
seconds per statement on Supabase, and the tests, whose tables are nearly
empty, do not see a query that goes past them.
