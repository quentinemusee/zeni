-- Transaction versions, so that the app downloads only what changed.
--
-- Every change of a transaction, or of its splits (its category), gives it a
-- new version from a sequence. The app compares the versions it holds with
-- `public.transaction_versions()` and fetches only the transactions whose
-- version differs; the ones missing from the list are gone.

create sequence private.transaction_version_seq;

alter table public.transactions
  add column version bigint not null
  default nextval('private.transaction_version_seq');

-- A changed transaction gets a new version.
create function private.bump_transaction_version()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- normalized_label is generated after BEFORE triggers (null in new here);
  -- it follows raw_label, which is compared.
  if to_jsonb(new) - 'normalized_label' - 'version'
     is distinct from to_jsonb(old) - 'normalized_label' - 'version' then
    new.version := nextval('private.transaction_version_seq');
  end if;
  return new;
end;
$$;

create trigger transactions_bump_version
before update on public.transactions
for each row execute function private.bump_transaction_version();

-- A change of splits changes the transaction's category.
create function private.bump_split_transaction_version()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  touched uuid[];
begin
  if tg_op = 'INSERT' then
    touched := array[new.transaction_id];
  elsif tg_op = 'DELETE' then
    touched := array[old.transaction_id];
  else
    touched := array[old.transaction_id, new.transaction_id];
  end if;
  update public.transactions
  set version = nextval('private.transaction_version_seq')
  where id = any (touched);
  return null;
end;
$$;

create trigger transaction_splits_bump_version
after insert or update or delete on public.transaction_splits
for each row execute function private.bump_split_transaction_version();

revoke execute on function
  private.bump_transaction_version(),
  private.bump_split_transaction_version()
from public, anon, authenticated;

-- Same columns, plus the version.
create or replace view public.v_transactions
with (security_invoker = true)
as
select
  t.id,
  t.account_id,
  a.owner_space_id as space_id,
  t.booked_at,
  t.value_at,
  t.amount_cents,
  t.currency,
  t.raw_label,
  t.normalized_label,
  t.counterparty,
  t.status,
  t.transfer_pair_id,
  s.split_count,
  case when s.split_count = 1 then s.category_id end as category_id,
  coalesce(s.manual, false) as manually_categorized,
  t.version
from public.transactions t
join public.accounts a on a.id = t.account_id
left join lateral (
  select
    count(*)::integer as split_count,
    min(x.category_id::text)::uuid as category_id,
    bool_or(x.source = 'manual') as manual
  from public.transaction_splits x
  where x.transaction_id = t.id
) s on true
where t.mirror_of is null;

-- The id and version of every transaction the caller can see, in one
-- response: [[id, version], ...].
create function public.transaction_versions()
returns json
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(json_agg(json_build_array(v.id, v.version)), '[]'::json)
  from public.v_transactions v;
$$;

revoke execute on function public.transaction_versions() from public, anon;
grant execute on function public.transaction_versions() to authenticated;
