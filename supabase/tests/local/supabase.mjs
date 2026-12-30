// A Supabase database in PGlite (Postgres 17 compiled to WebAssembly), close
// enough to the `supabase/postgres` image for the migrations and the pgTAP
// tests to behave as they do in CI.
//
// What is real: Postgres itself, pgTAP, pgcrypto, the roles with their
// attributes and memberships, the default privileges, row level security.
// `postgres` is NOT a superuser, exactly as on Supabase: a migration that
// needs one fails here too.
//
// What is a stub, because it needs a background worker or a native library:
//   pg_cron         cron.job, cron.schedule, cron.unschedule; nothing runs
//   pg_net          net.http_post fills net.http_request_queue; nothing is sent
//   supabase_vault  same table, view and functions; the secrets are encoded,
//                   not encrypted
//   auth            auth.users and the claim helpers, without the Auth server

import { PGlite } from "@electric-sql/pglite";
import { pgcrypto } from "@electric-sql/pglite/contrib/pgcrypto";
import { pgtap } from "@electric-sql/pglite/pgtap";

import { splitStatements } from "./sql.mjs";

/** Extensions that exist here as stubs: `create extension` is left out. */
const STUBBED_EXTENSIONS = ["pg_cron", "pg_net", "supabase_vault"];

const CREATE_EXTENSION =
  /^create\s+extension\s+(?:if\s+not\s+exists\s+)?"?([a-z0-9_-]+)"?/i;

const ROLES = `
-- PGlite's bootstrap superuser is called postgres. On Supabase the superuser
-- is supabase_admin and postgres is a mere (powerful) role.
create role supabase_admin login superuser createdb createrole replication bypassrls;
set session authorization supabase_admin;
alter role postgres rename to pglite_bootstrap;

create role postgres login createdb createrole replication bypassrls;
create role anon nologin noinherit;
create role authenticated nologin noinherit;
create role service_role nologin noinherit bypassrls;
create role authenticator login noinherit;
create role supabase_auth_admin login noinherit createrole;

grant anon, authenticated, service_role to authenticator;
grant anon, authenticated, service_role, authenticator, pg_monitor, pg_read_all_data, pg_signal_backend
  to postgres with admin option;

alter database postgres owner to postgres;
`;

const PRIVILEGES = `
grant usage on schema public to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on tables to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on functions to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on sequences to postgres, anon, authenticated, service_role;

create publication supabase_realtime;
alter publication supabase_realtime owner to postgres;
`;

const EXTENSIONS = `
create schema extensions;
grant usage on schema extensions to anon, authenticated, service_role;
grant all on schema extensions to postgres;
create extension pgcrypto with schema extensions;
create extension pgtap with schema extensions;
`;

const AUTH = `
create schema auth authorization supabase_admin;
grant usage on schema auth to anon, authenticated, service_role, postgres;
grant all on schema auth to supabase_auth_admin;

create table auth.users (
  instance_id uuid,
  id uuid primary key,
  aud varchar(255),
  role varchar(255),
  email varchar(255),
  encrypted_password varchar(255),
  email_confirmed_at timestamptz,
  email_change varchar(255),
  last_sign_in_at timestamptz,
  raw_app_meta_data jsonb,
  raw_user_meta_data jsonb,
  is_super_admin boolean,
  created_at timestamptz,
  updated_at timestamptz,
  phone text unique,
  banned_until timestamptz,
  is_sso_user boolean not null default false,
  deleted_at timestamptz,
  is_anonymous boolean not null default false
);
alter table auth.users owner to supabase_auth_admin;
alter table auth.users enable row level security;
grant all on auth.users to postgres;

create function auth.uid() returns uuid language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role')
  )::text
$$;
create function auth.email() returns text language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.email', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'email')
  )::text
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')
  )::jsonb
$$;
alter function auth.uid() owner to supabase_auth_admin;
alter function auth.role() owner to supabase_auth_admin;
alter function auth.email() owner to supabase_auth_admin;
alter function auth.jwt() owner to supabase_auth_admin;
`;

const VAULT = `
create schema vault;

create table vault.secrets (
  id uuid primary key default gen_random_uuid(),
  name text,
  description text not null default '',
  secret text not null,
  key_id uuid,
  nonce bytea default extensions.gen_random_bytes(16),
  created_at timestamptz not null default current_timestamp,
  updated_at timestamptz not null default current_timestamp
);
create unique index secrets_name_idx on vault.secrets (name) where name is not null;

create view vault.decrypted_secrets as
select
  id, name, description, secret,
  convert_from(decode(secret, 'base64'), 'utf8') as decrypted_secret,
  key_id, nonce, created_at, updated_at
from vault.secrets;

create function vault.create_secret(
  new_secret text, new_name text = null, new_description text = '', new_key_id uuid = null
) returns uuid language sql security definer set search_path = '' as $$
  insert into vault.secrets (secret, name, description)
  values (encode(convert_to(new_secret, 'utf8'), 'base64'), new_name, new_description)
  returning id
$$;
create function vault.update_secret(
  secret_id uuid, new_secret text = null, new_name text = null,
  new_description text = null, new_key_id uuid = null
) returns void language sql security definer set search_path = '' as $$
  update vault.secrets s set
    secret = coalesce(encode(convert_to(new_secret, 'utf8'), 'base64'), s.secret),
    name = coalesce(new_name, s.name),
    description = coalesce(new_description, s.description),
    updated_at = now()
  where s.id = secret_id
$$;

revoke all on function vault.create_secret, vault.update_secret from public;
grant usage on schema vault to postgres with grant option;
grant select, delete, truncate, references on vault.secrets, vault.decrypted_secrets
  to postgres with grant option;
grant execute on function vault.create_secret, vault.update_secret to postgres with grant option;
grant usage on schema vault to service_role;
grant select, delete on vault.secrets, vault.decrypted_secrets to service_role;
grant execute on function vault.create_secret, vault.update_secret to service_role;
`;

const CRON = `
create schema cron;

create table cron.job (
  jobid bigserial primary key,
  schedule text not null,
  command text not null,
  nodename text not null default 'localhost',
  nodeport integer not null default 5432,
  database text not null default current_database(),
  username text not null default current_user,
  active boolean not null default true,
  jobname name,
  constraint jobname_username_uniq unique (jobname, username)
);
alter table cron.job enable row level security;
create policy cron_job_policy on cron.job using (username = current_user);

create function cron.schedule(job_name name, schedule text, command text)
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  job_id bigint;
begin
  insert into cron.job as j (jobname, schedule, command, username)
  values (job_name, schedule.schedule, schedule.command, session_user)
  on conflict on constraint jobname_username_uniq
    do update set schedule = excluded.schedule, command = excluded.command
  returning j.jobid into job_id;
  return job_id;
end;
$$;
create function cron.unschedule(job_name name)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  delete from cron.job where jobname = job_name and username = session_user;
  if not found then
    raise exception 'could not find valid entry for job ''%''', job_name;
  end if;
  return true;
end;
$$;

grant usage on schema cron to postgres with grant option;
grant execute on all functions in schema cron to postgres with grant option;
grant select on cron.job to postgres with grant option;
`;

const NET = `
create schema net;

create domain net.http_method as text check (value in ('GET', 'POST', 'DELETE'));
create unlogged table net.http_request_queue (
  id bigserial,
  method net.http_method not null,
  url text not null,
  headers jsonb,
  body bytea,
  timeout_milliseconds integer not null
);

create function net.http_post(
  url text,
  body jsonb default '{}'::jsonb,
  params jsonb default '{}'::jsonb,
  headers jsonb default '{"Content-Type": "application/json"}'::jsonb,
  timeout_milliseconds integer default 5000
) returns bigint language sql volatile as $$
  insert into net.http_request_queue (method, url, headers, body, timeout_milliseconds)
  values ('POST', url, headers, convert_to(body::text, 'UTF8'), timeout_milliseconds)
  returning id
$$;

grant usage on schema net to public;
grant all on all sequences in schema net to public;
grant all on all tables in schema net to public;
`;

/** Settings a Supabase connection starts with. */
const SESSION = `
set search_path to "$user", public, extensions;
set timezone to 'UTC';
`;

/** An empty Supabase database, before any migration. */
export async function createSupabase() {
  const db = await PGlite.create({ extensions: { pgcrypto, pgtap } });
  await db.exec(ROLES);
  await db.exec(EXTENSIONS + PRIVILEGES + AUTH + VAULT + CRON + NET);
  await db.exec(SESSION);
  return db;
}

/** The following statements run as `role`, as if it had just logged in. */
export async function connectAs(db, role) {
  await db.exec(`set session authorization ${role}; set role none;`);
}

/**
 * Runs a script statement by statement, and stops at the first error, which
 * then carries the `line` of its statement.
 *
 * @param {(rows: unknown[][]) => void} [onRows] called with every result
 */
export async function runScript(db, sql, onRows = () => {}) {
  for (const { text, line } of splitStatements(sql)) {
    const extension = CREATE_EXTENSION.exec(text)?.[1];
    if (STUBBED_EXTENSIONS.includes(extension)) continue;
    try {
      const results = await db.exec(text, { rowMode: "array" });
      for (const { rows } of results) onRows(rows);
    } catch (error) {
      error.line = line;
      throw error;
    }
  }
}
