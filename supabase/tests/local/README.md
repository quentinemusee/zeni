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
