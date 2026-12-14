-- Remittance lines of the history, fetched once.
--
-- The sync only fetches the last days of an account, so transactions
-- imported before remittance_lines existed never get their lines. An
-- account whose transactions lack lines is fetched over its whole history
-- once, with the user present (an unattended fetch counts in the bank's
-- daily limit); it is then marked so that it is never fetched whole again.

create table private.remittance_backfills (
  account_id uuid primary key
    references public.accounts (id) on delete cascade,
  done_at timestamptz not null default now()
);

alter table private.remittance_backfills enable row level security;

-- Whether the sync should fetch the whole history of an account once.
create function public.bank_remittance_backfill_needed(p_account_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
      select 1 from private.remittance_backfills b
      where b.account_id = p_account_id
    )
    and exists (
      select 1 from public.transactions t
      where t.account_id = p_account_id and t.remittance_lines is null
    );
$$;

-- The whole history of an account was fetched (or the bank refused it).
create function public.bank_remittance_backfill_done(p_account_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.remittance_backfills (account_id)
  values (p_account_id)
  on conflict (account_id) do nothing;
$$;

revoke execute on function
  public.bank_remittance_backfill_needed(uuid),
  public.bank_remittance_backfill_done(uuid)
from public, anon, authenticated;

grant execute on function
  public.bank_remittance_backfill_needed(uuid),
  public.bank_remittance_backfill_done(uuid)
to service_role;
