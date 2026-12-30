-- Bank sessions: the right one, and closed for good.
--
-- * The provider gives a consent request and the session it opens the same
--   mark (`psu_id_hash` at Enable Banking). It is kept with the request, so
--   that bank-complete refuses a code issued for another request, of the same
--   bank included.
-- * A session the provider would not close is kept in Vault, with nothing of
--   its user, and tried again by the daily bank-sync, seven times at most;
--   then it is forgotten. Without this its consent stayed open at the bank
--   until it expired.

-- ---------------------------------------------------------------------------
-- The mark of a request
-- ---------------------------------------------------------------------------

-- Null for a request started before this migration, or when the provider gives
-- none: nothing is compared then.
alter table private.bank_auth_requests add column session_mark text;

create function public.bank_mark_auth_request(p_state uuid, p_mark text)
returns void
language sql
security definer
set search_path = ''
as $$
  update private.bank_auth_requests set session_mark = p_mark
  where state = p_state;
$$;

-- Same contract, with the mark: a function cannot change what it returns.
drop function public.bank_consume_auth_request(uuid, uuid);

create function public.bank_consume_auth_request(
  p_state uuid,
  p_owner_id uuid
)
returns table (
  connection_id uuid,
  institution_name text,
  institution_country text,
  session_mark text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  consumed private.bank_auth_requests;
begin
  delete from private.bank_auth_requests r
  where r.state = p_state
    and r.owner_id = p_owner_id
    and r.created_at > now() - interval '1 hour'
  returning r.* into consumed;

  if consumed.state is null then
    raise exception 'unknown or expired state' using errcode = '42501';
  end if;

  connection_id := consumed.connection_id;
  institution_name := consumed.institution_name;
  institution_country := consumed.institution_country;
  session_mark := consumed.session_mark;
  return next;
end;
$$;

-- ---------------------------------------------------------------------------
-- The sessions still to close
-- ---------------------------------------------------------------------------

create table private.bank_sessions_to_close (
  id uuid primary key default gen_random_uuid(),
  vault_secret_id uuid not null,
  -- How many times the daily job tried.
  attempts integer not null default 0,
  tried_at timestamptz,
  created_at timestamptz not null default now()
);

alter table private.bank_sessions_to_close enable row level security;
revoke all on private.bank_sessions_to_close from public, anon, authenticated;

create trigger bank_sessions_to_close_delete_secret
after delete on private.bank_sessions_to_close
for each row execute function private.delete_bank_session_secret();

create function public.bank_keep_session_to_close(p_session_id text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.bank_sessions_to_close (vault_secret_id)
  values (vault.create_secret(
    p_session_id, null, 'Provider session still to close'));
$$;

-- Takes up to p_limit sessions to try again, the oldest first, and forgets
-- those tried seven times. Each is given once in twelve hours: a second run
-- the same day does not use its attempts up.
create function public.bank_claim_sessions_to_close(p_limit integer default 50)
returns table (id uuid, session_id text)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  delete from private.bank_sessions_to_close c
  where c.attempts >= 7 and c.tried_at < now() - interval '12 hours';

  return query
  with picked as (
    select c.id from private.bank_sessions_to_close c
    where c.attempts < 7
      and (c.tried_at is null or c.tried_at < now() - interval '12 hours')
    order by c.created_at, c.id
    limit p_limit
    for update skip locked
  ),
  claimed as (
    update private.bank_sessions_to_close c
    set attempts = c.attempts + 1, tried_at = now()
    from picked p
    where c.id = p.id
    returning c.id, c.vault_secret_id
  )
  select c.id, d.decrypted_secret
  from claimed c
  join vault.decrypted_secrets d on d.id = c.vault_secret_id;
end;
$$;

create function public.bank_session_closed(p_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.bank_sessions_to_close where id = p_id;
$$;

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

revoke execute on function
  public.bank_mark_auth_request(uuid, text),
  public.bank_consume_auth_request(uuid, uuid),
  public.bank_keep_session_to_close(text),
  public.bank_claim_sessions_to_close(integer),
  public.bank_session_closed(uuid)
from public, anon, authenticated;

grant execute on function
  public.bank_mark_auth_request(uuid, text),
  public.bank_consume_auth_request(uuid, uuid),
  public.bank_keep_session_to_close(text),
  public.bank_claim_sessions_to_close(integer),
  public.bank_session_closed(uuid)
to service_role;
