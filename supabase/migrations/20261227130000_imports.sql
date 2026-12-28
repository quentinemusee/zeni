-- V1.1: the operations that a bank gives in a file (CSV).
--
-- For an old history, for an account kept by hand, and for the day a bank
-- stops answering. The app reads the file and sends its lines; which ones the
-- account already has is decided here, once for the preview and the import:
--
-- * one transaction for one line, of the same amount, at most four days apart:
--   a file may give another date than the API of the bank;
-- * those whose labels look alike first, then the closest;
-- * before the first line of the file and after its last one, only those whose
--   labels look alike: the file says nothing of these days.
--
-- An import moves the balance by what it brings after the last balance known,
-- and can be undone. That balance dates from the last day of the file, not
-- from the day it was imported: the account is known up to there. When the
-- bank answers again, its transactions take the place of the lines in the same
-- way, which keep their categories.

-- ---------------------------------------------------------------------------
-- Imports
-- ---------------------------------------------------------------------------

create table public.account_imports (
  -- Chosen by the app: asked twice, an import is done once.
  id uuid primary key,
  account_id uuid not null references public.accounts (id) on delete cascade,
  imported_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  -- What the file covers.
  first_on date not null,
  last_on date not null,
  added_count integer not null check (added_count > 0),
  -- The operations booked until that day are in the balance of the account.
  counted_until date not null,
  -- The time of the balance it gave to the account; null when it left the
  -- balance alone.
  balance_at timestamptz,
  -- The balance before the import, for the day it is undone.
  old_balance_cents bigint not null,
  old_expected_balance_cents bigint,
  old_balance_at timestamptz
);

create index account_imports_account_idx
  on public.account_imports (account_id, created_at desc);
create index account_imports_imported_by_idx
  on public.account_imports (imported_by);

alter table public.account_imports enable row level security;

-- Those who can undo it: the members of the space of the account.
create policy "Members see the imports of their accounts"
on public.account_imports for select to authenticated
using (
  exists (
    select 1 from public.accounts a
    where a.id = account_id and public.is_space_member(a.owner_space_id)
  )
);

revoke all on public.account_imports from anon, authenticated;
grant select on public.account_imports to authenticated;

-- The import a transaction comes from, until its bank knows it too.
alter table public.transactions
  add column import_id uuid references public.account_imports (id)
    on delete set null;

create index transactions_import_id_idx
  on public.transactions (import_id) where import_id is not null;

-- ---------------------------------------------------------------------------
-- Sorting thousands of transactions at once
-- ---------------------------------------------------------------------------

-- Same contract; one statement moves all the versions, however many splits
-- it touched.
create function private.bump_split_transactions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    update public.transactions t
    set version = nextval('private.transaction_version_seq')
    where t.id in (
      select o.transaction_id from old_splits o
      union
      select n.transaction_id from new_splits n
    );
  else
    update public.transactions t
    set version = nextval('private.transaction_version_seq')
    where t.id in (select s.transaction_id from changed_splits s);
  end if;
  return null;
end;
$$;

drop trigger transaction_splits_bump_version on public.transaction_splits;
create trigger transaction_splits_bump_inserted
after insert on public.transaction_splits
referencing new table as changed_splits
for each statement execute function private.bump_split_transactions();
create trigger transaction_splits_bump_deleted
after delete on public.transaction_splits
referencing old table as changed_splits
for each statement execute function private.bump_split_transactions();
create trigger transaction_splits_bump_updated
after update on public.transaction_splits
referencing old table as old_splits new table as new_splits
for each statement execute function private.bump_split_transactions();

-- Same contract; only looks closer at the debits that may have another side.
create or replace function private.match_transfers(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  debit record;
  target uuid;
begin
  for debit in
    select t.id, t.account_id, t.amount_cents, t.booked_at
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = p_space_id
      and not a.is_card
      and t.amount_cents < 0
      and t.transfer_pair_id is null
      and t.mirror_of is null
      and exists (
        select 1 from public.transactions c
        where c.amount_cents = -t.amount_cents
          and c.booked_at between t.booked_at - 3 and t.booked_at + 3
          and c.account_id <> t.account_id
          and c.transfer_pair_id is null
          and c.mirror_of is null
      )
    order by t.booked_at, t.id
  loop
    select t.id into target
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = p_space_id
      and not a.is_card
      and t.account_id <> debit.account_id
      and t.amount_cents = -debit.amount_cents
      and t.booked_at between debit.booked_at - 3 and debit.booked_at + 3
      and t.transfer_pair_id is null
      and t.mirror_of is null
    order by abs(t.booked_at - debit.booked_at), t.booked_at, t.id
    limit 1;

    if target is not null then
      update public.transactions set transfer_pair_id = target
      where id = debit.id;
      update public.transactions set transfer_pair_id = debit.id
      where id = target;
    end if;
  end loop;
end;
$$;

-- Same contract; looks for a category once for each label.
create or replace function private.refresh_account_categories(
  p_account_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts%rowtype;
  institution text;
  affected text[];
begin
  select * into account from public.accounts where id = p_account_id;
  if not found then
    return;
  end if;

  if account.connection_id is not null then
    perform private.match_card_mirrors(account.connection_id);
    select c.institution_name into institution
    from public.bank_connections c where c.id = account.connection_id;
    affected := private.refresh_signatures(institution);
  end if;
  perform private.match_transfers(account.owner_space_id);

  update public.transaction_splits s
  set category_id = private.system_category(a.owner_space_id, 'transfer')
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where s.transaction_id = t.id
    and a.owner_space_id = account.owner_space_id
    and t.transfer_pair_id is not null
    and s.source = 'auto'
    and s.category_id
      <> private.system_category(a.owner_space_id, 'transfer');

  create temporary table unsorted on commit drop as
  select t.id, t.amount_cents, t.normalized_label, t.signature,
    t.transfer_pair_id is not null as is_transfer
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = account.owner_space_id
    and t.mirror_of is null
    and not exists (
      select 1 from public.transaction_splits s where s.transaction_id = t.id
    );

  with labels as (
    select distinct u.normalized_label, u.signature, u.is_transfer
    from pg_temp.unsorted u
  ),
  sorted as materialized (
    select l.*, private.auto_category(
      account.owner_space_id, l.normalized_label, l.is_transfer, l.signature
    ) as category_id
    from labels l
  )
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select u.id, s.category_id, u.amount_cents, account.owner_space_id, 'auto'
  from pg_temp.unsorted u
  join sorted s on s.normalized_label = u.normalized_label
    and s.is_transfer = u.is_transfer
    and s.signature is not distinct from u.signature;

  -- New transactions can make a signature shared: their signatures are
  -- sorted again everywhere.
  affected := coalesce(affected, '{}') || coalesce((
    select array_agg(distinct u.signature) from pg_temp.unsorted u
    where u.signature is not null
  ), '{}');
  drop table pg_temp.unsorted;
  perform private.recategorize_signatures(affected);
end;
$$;

-- Same contract; looks for a category once for each label of a space.
create or replace function private.recategorize_signatures(p_signatures text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(cardinality(p_signatures), 0) = 0 then
    return;
  end if;

  with splits as materialized (
    select s.id, s.category_id, a.owner_space_id as space_id,
      t.normalized_label, t.signature
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.transaction_splits s on s.transaction_id = t.id
    where t.signature = any (p_signatures)
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and s.source = 'auto'
      and not exists (
        select 1 from public.transaction_splits o
        where o.transaction_id = t.id and o.id <> s.id
      )
  ),
  labels as (
    select distinct s.space_id, s.normalized_label, s.signature from splits s
  ),
  sorted as materialized (
    select l.*, private.auto_category(
      l.space_id, l.normalized_label, false, l.signature
    ) as category_id
    from labels l
  )
  update public.transaction_splits t
  set category_id = x.category_id
  from splits s
  join sorted x using (space_id, normalized_label, signature)
  where t.id = s.id and s.category_id <> x.category_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Which lines are already there
-- ---------------------------------------------------------------------------

-- Pairs lines ({line, booked_at, amount_cents, raw_label, counterparty}) with
-- the transactions of an account, or with those it was given by a file only.
create function private.pair_lines(
  p_account_id uuid,
  p_lines jsonb,
  p_from_files boolean default false
)
returns table (line integer, transaction_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  first_on date;
  last_on date;
begin
  select min(l.booked_at), max(l.booked_at) into first_on, last_on
  from jsonb_to_recordset(p_lines) as l (booked_at date);
  create temporary table pairs (
    line integer primary key,
    transaction_id uuid not null unique
  ) on commit drop;

  -- The best pairs come first; the next ones that share a line or a
  -- transaction with them are left out.
  insert into pg_temp.pairs
  with lines as (
    select l.line, l.booked_at, l.amount_cents,
      ' ' || public.normalize_label(l.raw_label) || ' ' as label,
      ' ' || nullif(public.normalize_label(l.counterparty), '') || ' ' as name
    from jsonb_to_recordset(p_lines) as l (
      line integer, booked_at date, amount_cents bigint, raw_label text,
      counterparty text
    )
  )
  select l.line, t.id
  from lines l
  join public.transactions t
    on t.account_id = p_account_id
    and t.amount_cents = l.amount_cents
    and t.booked_at between l.booked_at - 4 and l.booked_at + 4
    and (t.import_id is not null or not p_from_files)
  cross join lateral (
    select ' ' || t.normalized_label || ' ' as label,
      ' ' || nullif(t.signature, '') || ' ' as merchant
  ) known
  cross join lateral (
    select coalesce(length(l.label) > 4 and strpos(known.label, l.label) > 0, false)
      or coalesce(strpos(l.label, known.merchant) > 0, false)
      or coalesce(strpos(known.label, l.name) > 0, false) as alike
  ) labels
  where labels.alike or t.booked_at between first_on and last_on
  order by not labels.alike, abs(t.booked_at - l.booked_at), l.line,
    t.booked_at, t.id
  on conflict do nothing;

  return query select x.line, x.transaction_id from pg_temp.pairs x;
  drop table pg_temp.pairs;
end;
$$;

-- ---------------------------------------------------------------------------
-- Access and balance
-- ---------------------------------------------------------------------------

-- One ingest at a time per bank: refreshing its transactions rewrites its word
-- lists and all its signatures, so two accounts of a bank would collide or
-- deadlock. To take before any write.
create function private.lock_bank(p_account_id uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  select pg_advisory_xact_lock(
    hashtext('bank_ingest_transactions'), hashtext(c.institution_name)
  )
  from public.accounts a
  join public.bank_connections c on c.id = a.connection_id
  where a.id = p_account_id;
$$;

-- The account whose operations the caller may import, or an error.
create function private.import_account(p_account_id uuid)
returns public.accounts
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  target public.accounts;
begin
  select * into target from public.accounts where id = p_account_id;
  if not found or not public.is_space_member(target.owner_space_id) then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if target.is_card then
    raise exception 'a card has no operations of its own' using errcode = '22023';
  end if;
  return target;
end;
$$;

-- The same, kept for the caller until the end of the transaction. The bank
-- first, as bank_ingest_transactions does.
create function private.lock_import_account(p_account_id uuid)
returns public.accounts
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.lock_bank(p_account_id);
  perform 1 from public.accounts where id = p_account_id for update;
  return private.import_account(p_account_id);
end;
$$;

-- The day whose operations, and those before, are in the balance of p_account.
-- A balance that comes from an import keeps the day it was counted from: what
-- a later file brings after it is still missing. Two files that end the same
-- day give the same time to the balance: the last one tells.
create function private.counted_until(p_account public.accounts)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select i.counted_until from public.account_imports i
     where i.account_id = p_account.id and i.balance_at = p_account.balance_at
     order by i.created_at desc
     limit 1),
    p_account.balance_at::date,
    current_date
  );
$$;

-- The lines sent by the app, or an error for those no file could give: a
-- bank may tell what it will book in the next days, not later. A date read
-- wrong would say that the account is known for months to come.
create function private.check_import_lines(p_lines jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if coalesce(jsonb_typeof(p_lines), '') <> 'array'
    or jsonb_array_length(p_lines) not between 1 and 10000
  then
    raise exception 'between 1 and 10,000 lines' using errcode = '22023';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(p_lines) as l (
      line integer, booked_at date, amount_cents bigint, raw_label text
    )
    where l.line is null
      or l.booked_at is null
      or l.booked_at not between date '1970-01-01' and current_date + 7
      or coalesce(l.amount_cents, 0) = 0
      or l.raw_label is null
  ) then
    raise exception 'invalid line' using errcode = '22023';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Client RPCs
-- ---------------------------------------------------------------------------

-- What importing p_lines would do: the lines already there, with their
-- transactions, and the day after which a new line moves the balance.
create function public.preview_import(p_account_id uuid, p_lines jsonb)
returns json
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.accounts;
begin
  target := private.import_account(p_account_id);
  perform private.check_import_lines(p_lines);
  return json_build_object(
    'known', coalesce((
      select json_agg(
        json_build_object(
          'line', p.line, 'transaction_id', p.transaction_id
        ) order by p.line
      )
      from private.pair_lines(p_account_id, p_lines) p
    ), '[]'::json),
    'balance_cents', target.balance_cents,
    'counted_until', private.counted_until(target)
  );
end;
$$;

-- Imports the lines of a file into an account; returns how many it added.
-- Every line is sent, for those left out hold their transactions back; the
-- "choice" of a line is 'new' (add it unless the account has it), 'add' (add
-- it anyway) or 'skip'. p_balance_cents is the balance after these lines, when
-- the file or the user gives it. The balance then dates from the last day of
-- the file, as contribution_months_at reads the day an account linked to a
-- bank is known up to in it; never from later than now, nor from earlier than
-- the balance it replaces. Years of operations may take longer than what the
-- API gives a request, unless the function says so.
create function public.import_lines(
  p_import_id uuid,
  p_account_id uuid,
  p_lines jsonb,
  p_balance_cents bigint default null
)
returns integer
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  target public.accounts;
  moment timestamptz := clock_timestamp();
  counted date;
  first_line date;
  last_line date;
  balance_time timestamptz;
  added integer;
  moved bigint;
begin
  target := private.lock_import_account(p_account_id);
  -- The answer got lost, and the app asks again.
  select i.added_count into added
  from public.account_imports i
  where i.id = p_import_id and i.account_id = p_account_id;
  if found then
    return added;
  end if;
  perform private.check_import_lines(p_lines);
  counted := private.counted_until(target);

  create temporary table chosen on commit drop as
  select l.line, l.booked_at, l.amount_cents,
    left(btrim(l.raw_label), 500) as raw_label,
    nullif(left(btrim(l.counterparty), 200), '') as counterparty
  from jsonb_to_recordset(p_lines) as l (
    line integer, booked_at date, amount_cents bigint, raw_label text,
    counterparty text, choice text
  )
  left join private.pair_lines(p_account_id, p_lines) known on known.line = l.line
  where l.choice = 'add' or (l.choice = 'new' and known.line is null);

  select count(*), coalesce(sum(c.amount_cents) filter (
    where c.booked_at > counted), 0)
  into added, moved
  from pg_temp.chosen c;
  if added = 0 then
    drop table pg_temp.chosen;
    return 0;
  end if;

  select min(l.booked_at), max(l.booked_at) into first_line, last_line
  from jsonb_to_recordset(p_lines) as l (booked_at date);
  if moved <> 0 or p_balance_cents is not null then
    -- The middle of the last day, which is that day on every phone; greatest
    -- leaves out a balance that has no time.
    balance_time := greatest(
      target.balance_at,
      least(moment, (last_line + time '12:00') at time zone 'UTC')
    );
  end if;
  insert into public.account_imports (
    id, account_id, imported_by, created_at, first_on, last_on, added_count,
    counted_until, balance_at, old_balance_cents, old_expected_balance_cents,
    old_balance_at
  )
  values (
    p_import_id, p_account_id, (select auth.uid()), moment, first_line,
    last_line, added,
    -- A balance that is given counts every line of the file.
    case when p_balance_cents is null then counted
      else greatest(counted, last_line) end,
    balance_time, target.balance_cents, target.expected_balance_cents,
    target.balance_at
  );

  insert into public.transactions (
    account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
    counterparty, status, signature, import_id
  )
  select p_account_id, 'import:' || p_import_id || ':' || c.line, c.booked_at,
    c.amount_cents, target.currency, c.raw_label, c.counterparty, 'booked',
    -- Refreshed with the words of the bank, when there is one.
    case when length(s.signature) >= 3 then s.signature end,
    p_import_id
  from pg_temp.chosen c
  cross join lateral (
    select coalesce(
      nullif(public.normalize_label(c.counterparty), ''),
      public.normalize_label(c.raw_label)
    ) as signature
  ) s;
  drop table pg_temp.chosen;

  if balance_time is not null then
    update public.accounts
    set balance_cents = coalesce(p_balance_cents, balance_cents + moved),
        expected_balance_cents = case
          when p_balance_cents is null then expected_balance_cents + moved end,
        -- The balance comes from this import: see private.counted_until.
        balance_at = balance_time
    where id = p_account_id;
  end if;

  perform private.refresh_account_transactions(p_account_id);
  return added;
end;
$$;

-- Takes back the last import of an account: its transactions, but for those
-- the bank gave since, and the balance unless it changed since.
create function public.undo_import(p_import_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  undone public.account_imports;
  target public.accounts;
begin
  select * into undone from public.account_imports where id = p_import_id;
  if not found then
    raise exception 'import not found' using errcode = '42501';
  end if;
  target := private.lock_import_account(undone.account_id);
  if exists (
    select 1 from public.account_imports i
    where i.account_id = undone.account_id
      and i.created_at > undone.created_at
  ) then
    raise exception 'only the last import can be undone' using errcode = '22023';
  end if;

  -- The other sides of the transfers it had brought are sorted again.
  delete from public.transaction_splits s
  using public.transactions t, public.transactions other
  where other.import_id = undone.id
    and t.transfer_pair_id = other.id
    and s.transaction_id = t.id
    and s.source = 'auto';
  delete from public.transactions t where t.import_id = undone.id;

  if target.balance_at = undone.balance_at then
    update public.accounts
    set balance_cents = undone.old_balance_cents,
        expected_balance_cents = undone.old_expected_balance_cents,
        balance_at = undone.old_balance_at
    where id = target.id;
  end if;
  delete from public.account_imports where id = undone.id;

  perform private.refresh_account_transactions(target.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- The bank answers again
-- ---------------------------------------------------------------------------

-- Gives the transactions of the bank (pg_temp.incoming) that a file had
-- already brought to the account: they keep their id, hence their category and
-- their share. The bank may still change a pending one: it waits.
create function private.adopt_imported(p_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  create temporary table adopted on commit drop as
  select p.line, p.transaction_id
  from private.pair_lines(
    p_account_id,
    (
      select jsonb_agg(jsonb_build_object(
        'line', i.line, 'booked_at', i.booked_at,
        'amount_cents', i.amount_cents, 'raw_label', i.raw_label,
        'counterparty', i.counterparty
      ))
      from pg_temp.incoming i
      where not exists (
        select 1 from public.transactions t
        where t.account_id = p_account_id
          and t.provider_tx_id = i.provider_tx_id
      )
      and not exists (
        select 1 from public.transactions t
        where t.account_id = p_account_id and t.fingerprint = i.fingerprint
      )
      -- The bank may give the same one twice.
      and not exists (
        select 1 from pg_temp.incoming twin
        where twin.provider_tx_id = i.provider_tx_id and twin.line < i.line
      )
      and not exists (
        select 1 from pg_temp.incoming twin
        where twin.fingerprint = i.fingerprint and twin.line < i.line
      )
    ),
    true
  ) p;

  update public.transactions t
  set provider_tx_id = i.provider_tx_id,
      fingerprint = i.fingerprint,
      booked_at = i.booked_at,
      value_at = i.value_at,
      raw_label = coalesce(i.raw_label, ''),
      counterparty = i.counterparty,
      merchant_category_code = i.merchant_category_code,
      bank_transaction_code = i.bank_transaction_code,
      proprietary_code = i.proprietary_code,
      remittance_lines = i.remittance_lines,
      import_id = null
  from pg_temp.incoming i
  join pg_temp.adopted a on a.line = i.line
  where t.id = a.transaction_id and i.status = 'booked';

  delete from pg_temp.incoming i
  using pg_temp.adopted a
  where a.line = i.line;
  drop table pg_temp.adopted;
end;
$$;

-- Same contract; what a file had brought before the bank is not added again.
create or replace function public.bank_ingest_transactions(
  p_account_id uuid,
  p_since date,
  p_transactions jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted integer;
begin
  perform private.lock_bank(p_account_id);

  delete from public.transactions t
  where t.account_id = p_account_id
    and t.status = 'pending'
    and (p_since is null or t.booked_at >= p_since);

  create temporary table incoming on commit drop as
  select row_number() over ()::integer as line, x.*
  from jsonb_to_recordset(p_transactions) as x (
    provider_tx_id text,
    fingerprint text,
    booked_at date,
    value_at date,
    amount_cents bigint,
    currency text,
    raw_label text,
    counterparty text,
    status public.transaction_status,
    merchant_category_code text,
    bank_transaction_code text,
    proprietary_code text,
    remittance_lines text[]
  );

  update public.transactions t
  set merchant_category_code = coalesce(
        t.merchant_category_code, i.merchant_category_code),
      bank_transaction_code = coalesce(
        t.bank_transaction_code, i.bank_transaction_code),
      proprietary_code = coalesce(t.proprietary_code, i.proprietary_code),
      remittance_lines = coalesce(t.remittance_lines, i.remittance_lines)
  from pg_temp.incoming i
  where t.account_id = p_account_id
    and (
      (i.provider_tx_id is not null and t.provider_tx_id = i.provider_tx_id)
      or t.fingerprint = i.fingerprint
    )
    and (
      (t.merchant_category_code is null and i.merchant_category_code is not null)
      or (t.bank_transaction_code is null and i.bank_transaction_code is not null)
      or (t.proprietary_code is null and i.proprietary_code is not null)
      or (t.remittance_lines is null and i.remittance_lines is not null)
    );

  if exists (
    select 1 from public.transactions t
    where t.account_id = p_account_id and t.import_id is not null
  ) then
    perform private.adopt_imported(p_account_id);
  end if;

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status,
    merchant_category_code, bank_transaction_code, proprietary_code,
    remittance_lines
  )
  select p_account_id, i.provider_tx_id, i.fingerprint, i.booked_at,
    i.value_at, i.amount_cents, i.currency, coalesce(i.raw_label, ''),
    i.counterparty, i.status, i.merchant_category_code,
    i.bank_transaction_code, i.proprietary_code, i.remittance_lines
  from pg_temp.incoming i
  on conflict do nothing;

  get diagnostics inserted = row_count;
  drop table pg_temp.incoming;

  perform private.refresh_account_transactions(p_account_id);
  return inserted;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

revoke execute on function
  private.bump_split_transactions(),
  private.pair_lines(uuid, jsonb, boolean),
  private.lock_bank(uuid),
  private.import_account(uuid),
  private.lock_import_account(uuid),
  private.counted_until(public.accounts),
  private.check_import_lines(jsonb),
  private.adopt_imported(uuid)
from public, anon, authenticated;

revoke execute on function
  public.preview_import(uuid, jsonb),
  public.import_lines(uuid, uuid, jsonb, bigint),
  public.undo_import(uuid)
from public, anon;

grant execute on function
  public.preview_import(uuid, jsonb),
  public.import_lines(uuid, uuid, jsonb, bigint),
  public.undo_import(uuid)
to authenticated;

alter publication supabase_realtime add table public.account_imports;
