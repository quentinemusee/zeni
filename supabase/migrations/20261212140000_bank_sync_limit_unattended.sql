-- The daily limit of four bank accesses only applies when the user is not
-- there (PSD2 unattended access, what the nightly job does). Syncs the user
-- starts send the PSU headers and are not counted; a bank that still refuses
-- answers with its own rate limit error.

create or replace function public.bank_begin_sync(
  p_connection_id uuid,
  p_trigger public.bank_sync_trigger
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  run_id uuid;
begin
  -- Serializes concurrent syncs of the same connection.
  perform 1 from public.bank_connections
  where id = p_connection_id
  for update;

  if not found then
    raise exception 'connection not found' using errcode = '42501';
  end if;

  if p_trigger = 'scheduled' and (
    select count(*) from public.bank_sync_runs r
    where r.connection_id = p_connection_id
      and r.trigger = 'scheduled'
      and r.started_at >= date_trunc('day', now())
  ) >= 4 then
    raise exception 'daily sync limit reached' using errcode = 'Z0429';
  end if;

  insert into public.bank_sync_runs (connection_id, trigger)
  values (p_connection_id, p_trigger)
  returning id into run_id;

  return run_id;
end;
$$;
