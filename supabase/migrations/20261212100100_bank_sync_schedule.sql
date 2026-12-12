-- Milestone 2: daily bank sync.
--
-- pg_cron calls the bank-sync Edge Function through pg_net once a day. The
-- project URL and the shared cron secret are read from Vault at run time, so
-- no project-specific value is stored in this migration. Until both secrets
-- exist (`project_url`, `bank_sync_cron_secret`), the job does nothing.

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

create function private.request_bank_sync()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_url text;
  cron_secret text;
begin
  select decrypted_secret into project_url
  from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into cron_secret
  from vault.decrypted_secrets where name = 'bank_sync_cron_secret';

  if project_url is null or cron_secret is null then
    raise notice 'bank sync skipped: Vault secrets are missing';
    return;
  end if;

  perform net.http_post(
    url := project_url || '/functions/v1/bank-sync',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', cron_secret
    ),
    body := jsonb_build_object('trigger', 'scheduled'),
    timeout_milliseconds := 120000
  );
end;
$$;

revoke execute on function private.request_bank_sync()
  from public, anon, authenticated;

-- 04:00 UTC: before the users wake up, in Paris winter and summer time.
select cron.schedule(
  'bank-sync-daily',
  '0 4 * * *',
  'select private.request_bank_sync()'
);
