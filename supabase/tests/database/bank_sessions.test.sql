-- The sessions at the provider: tied to the request that opened them, and
-- closed for good.
begin;

create extension if not exists pgtap with schema extensions;

select plan(12);

insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com');

-- ---------------------------------------------------------------------------
-- The mark of a request
-- ---------------------------------------------------------------------------

set local role service_role;
create temporary table states on commit drop as
select n, public.bank_create_auth_request(
  '11111111-1111-1111-1111-111111111111', 'Mock Bank', 'FR') as state
from generate_series(1, 2) n;
select public.bank_mark_auth_request(
  (select state from pg_temp.states where n = 1), 'mark-1');
select results_eq(
  $$select x.institution_name, x.session_mark
    from pg_temp.states s
    cross join lateral public.bank_consume_auth_request(s.state,
      '11111111-1111-1111-1111-111111111111') x
    order by s.n$$,
  $$values ('Mock Bank', 'mark-1'), ('Mock Bank', null)$$,
  'a request comes back with its own mark, or without one'
);

-- ---------------------------------------------------------------------------
-- The sessions still to close
-- ---------------------------------------------------------------------------

select lives_ok(
  $$select public.bank_keep_session_to_close('session-' || n)
    from generate_series(1, 3) n$$,
  'a session that stays open is kept'
);
reset role;
select is(
  (select count(*) from private.bank_sessions_to_close c
   join vault.decrypted_secrets d on d.id = c.vault_secret_id
   where d.decrypted_secret like 'session-%'
     and to_jsonb(c)::text not like '%session-%'),
  3::bigint,
  'in Vault, not in the table'
);

set local role service_role;
select is(
  (select count(*) from public.bank_claim_sessions_to_close(2)),
  2::bigint,
  'a run takes a limited number'
);
select is(
  (select count(*) from public.bank_claim_sessions_to_close()),
  1::bigint,
  'another one the same day does not take them again'
);
reset role;

select public.bank_session_closed(c.id)
from private.bank_sessions_to_close c
join vault.decrypted_secrets d on d.id = c.vault_secret_id
where d.decrypted_secret = 'session-1';
select results_eq(
  $$select (select count(*) from private.bank_sessions_to_close),
    (select count(*) from vault.decrypted_secrets
     where decrypted_secret like 'session-%')$$,
  'values (2::bigint, 2::bigint)',
  'a closed session is forgotten, in Vault too'
);

-- One run a day.
create function pg_temp.next_day()
returns bigint
language plpgsql
as $$
begin
  update private.bank_sessions_to_close
  set tried_at = tried_at - interval '1 day';
  return (select count(*) from public.bank_claim_sessions_to_close());
end;
$$;
select results_eq(
  $$select pg_temp.next_day() from generate_series(1, 7)$$,
  $$select unnest(array[2, 2, 2, 2, 2, 2, 0])::bigint$$,
  'it is tried seven times'
);
select results_eq(
  $$select (select count(*) from private.bank_sessions_to_close),
    (select count(*) from vault.decrypted_secrets
     where decrypted_secret like 'session-%')$$,
  'values (0::bigint, 0::bigint)',
  'then forgotten, in Vault too'
);

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

select is_empty(
  $$select r.name, f.name
    from (values ('anon'), ('authenticated')) as r (name)
    cross join (values
      ('public.bank_mark_auth_request(uuid, text)'),
      ('public.bank_consume_auth_request(uuid, uuid)'),
      ('public.bank_keep_session_to_close(text)'),
      ('public.bank_claim_sessions_to_close(integer)'),
      ('public.bank_session_closed(uuid)')) as f (name)
    where has_function_privilege(r.name, f.name, 'execute')$$,
  'no user can touch any of it'
);
select ok(
  not has_table_privilege('authenticated', 'private.bank_sessions_to_close',
    'select, insert, update, delete'),
  'nor read the table'
);
select ok(
  (select c.relrowsecurity from pg_class c
   where c.oid = 'private.bank_sessions_to_close'::regclass),
  'which has row level security'
);
select ok(
  has_function_privilege('service_role',
    'public.bank_consume_auth_request(uuid, uuid)', 'execute'),
  'the functions keep their right to consume a request'
);

select * from finish();
rollback;
