-- Milestone 3: transactions and categories.
--
-- * Labels are normalized by a generic rule (no list of words): upper case,
--   no accents, punctuation as spaces, and every token holding a digit
--   (dates, card numbers, references, amounts) removed.
-- * Each space gets its own copy of the default categories (two levels,
--   translated by the app through name_key), so they can be renamed, hidden
--   and reordered; four system categories are fixed.
-- * Each transaction has one or more splits (transaction_splits) holding its
--   categories; the first split is set automatically, from the space rules.
-- * A correction creates or updates an exact rule on the normalized label.
-- * Card accounts that repeat the payments of a current account (same
--   connection, same amount, within 3 days) are marked as mirrors and left
--   out; transfers between two accounts of a space are paired and classed
--   as internal transfers.
--
-- Security: RLS on every table, clients read; writes go through
-- SECURITY DEFINER RPCs that check membership.

-- ---------------------------------------------------------------------------
-- Label normalization
-- ---------------------------------------------------------------------------

create function public.normalize_label(p_label text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select left(btrim(regexp_replace(
    regexp_replace(
      regexp_replace(
        translate(
          upper(coalesce(p_label, '')),
          'ÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝŸ',
          'AAAAAACEEEEIIIINOOOOOUUUUYY'
        ),
        '[^A-Z0-9&]+', ' ', 'g'
      ),
      '(^| )[A-Z&]*[0-9][A-Z0-9&]*', ' ', 'g'
    ),
    ' +', ' ', 'g'
  )), 200);
$$;

grant execute on function public.normalize_label(text)
to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Transactions: normalized label, card mirrors, internal transfers
-- ---------------------------------------------------------------------------

alter table public.transactions
  add column normalized_label text
    generated always as (public.normalize_label(raw_label)) stored,
  -- The current-account transaction this card transaction repeats.
  add column mirror_of uuid references public.transactions (id)
    on delete set null,
  -- The other leg of an internal transfer.
  add column transfer_pair_id uuid references public.transactions (id)
    on delete set null;

create index transactions_amount_idx
  on public.transactions (amount_cents, booked_at);
create index transactions_normalized_label_idx
  on public.transactions (normalized_label);
create index transactions_mirror_of_idx on public.transactions (mirror_of);
create index transactions_transfer_pair_id_idx
  on public.transactions (transfer_pair_id);

-- ---------------------------------------------------------------------------
-- Categories
-- ---------------------------------------------------------------------------

create type public.category_system_kind as enum (
  'income',
  'savings',
  'transfer',
  'uncategorized'
);

-- The default list copied into every space. Keys are translated by the app.
create table private.default_categories (
  key text primary key check (key ~ '^[a-z_]{1,40}$'),
  parent_key text references private.default_categories (key),
  icon text not null,
  position integer not null,
  system_kind public.category_system_kind unique
);

alter table private.default_categories enable row level security;

insert into private.default_categories
  (key, parent_key, icon, position, system_kind)
values
  ('income', null, 'payments', 0, 'income'),
  ('savings', null, 'savings', 1, 'savings'),
  ('transfer', null, 'sync_alt', 2, 'transfer'),
  ('uncategorized', null, 'help_outline', 3, 'uncategorized'),
  ('housing', null, 'home', 10, null),
  ('food', null, 'restaurant', 11, null),
  ('transport', null, 'directions_car', 12, null),
  ('health', null, 'medical_services', 13, null),
  ('leisure', null, 'sports_esports', 14, null),
  ('shopping', null, 'shopping_bag', 15, null),
  ('finance', null, 'account_balance', 16, null),
  ('education', null, 'school', 17, null),
  ('cash', null, 'local_atm', 18, null),
  ('other', null, 'category', 19, null);

insert into private.default_categories
  (key, parent_key, icon, position, system_kind)
values
  ('rent', 'housing', 'key', 0, null),
  ('mortgage', 'housing', 'real_estate_agent', 1, null),
  ('energy', 'housing', 'bolt', 2, null),
  ('water', 'housing', 'water_drop', 3, null),
  ('internet_phone', 'housing', 'wifi', 4, null),
  ('home_insurance', 'housing', 'shield', 5, null),
  ('home_maintenance', 'housing', 'handyman', 6, null),
  ('groceries', 'food', 'shopping_cart', 0, null),
  ('restaurants', 'food', 'restaurant', 1, null),
  ('fuel', 'transport', 'local_gas_station', 0, null),
  ('tolls_parking', 'transport', 'local_parking', 1, null),
  ('public_transport', 'transport', 'directions_bus', 2, null),
  ('train_plane', 'transport', 'train', 3, null),
  ('vehicle_maintenance', 'transport', 'build', 4, null),
  ('vehicle_insurance', 'transport', 'shield', 5, null),
  ('doctor', 'health', 'local_hospital', 0, null),
  ('pharmacy', 'health', 'local_pharmacy', 1, null),
  ('health_insurance', 'health', 'health_and_safety', 2, null),
  ('outings', 'leisure', 'local_activity', 0, null),
  ('sport', 'leisure', 'fitness_center', 1, null),
  ('holidays', 'leisure', 'beach_access', 2, null),
  ('subscriptions', 'leisure', 'subscriptions', 3, null),
  ('culture', 'leisure', 'menu_book', 4, null),
  ('clothing', 'shopping', 'checkroom', 0, null),
  ('electronics', 'shopping', 'devices', 1, null),
  ('home_goods', 'shopping', 'chair', 2, null),
  ('gifts', 'shopping', 'card_giftcard', 3, null),
  ('bank_fees', 'finance', 'receipt_long', 0, null),
  ('insurance', 'finance', 'shield', 1, null),
  ('taxes', 'finance', 'gavel', 2, null),
  ('loans', 'finance', 'request_quote', 3, null);

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  parent_id uuid references public.categories (id) on delete cascade,
  -- Default categories: translated by the app until renamed.
  name_key text,
  name text check (name is null or length(btrim(name)) between 1 and 50),
  -- Material Symbols name.
  icon text check (icon is null or icon ~ '^[a-z0-9_]{1,60}$'),
  -- #RRGGBB.
  color text check (color is null or color ~ '^#[0-9A-F]{6}$'),
  system_kind public.category_system_kind,
  position integer not null default 0,
  hidden boolean not null default false,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint categories_named check (name_key is not null or name is not null),
  constraint categories_system_top_level check (
    system_kind is null or (parent_id is null and not hidden)
  ),
  constraint categories_system_unique unique (space_id, system_kind),
  constraint categories_name_key_unique unique (space_id, name_key)
);

create index categories_space_id_idx on public.categories (space_id);
create index categories_parent_id_idx on public.categories (parent_id);

create trigger categories_set_updated_at
before update on public.categories
for each row execute function public.set_updated_at();

-- Two levels, within one space.
create function private.check_category_parent()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.parent_id is not null and not exists (
    select 1 from public.categories p
    where p.id = new.parent_id
      and p.space_id = new.space_id
      and p.parent_id is null
      and p.system_kind is null
  ) then
    raise exception 'a subcategory needs a top-level, non-system category of its space'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger categories_check_parent
before insert or update of parent_id, space_id on public.categories
for each row execute function private.check_category_parent();

create function private.seed_categories(p_space_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.categories (space_id, name_key, icon, position, system_kind)
  select p_space_id, d.key, d.icon, d.position, d.system_kind
  from private.default_categories d
  where d.parent_key is null
  on conflict do nothing;

  insert into public.categories (space_id, parent_id, name_key, icon, position)
  select p_space_id, p.id, d.key, d.icon, d.position
  from private.default_categories d
  join public.categories p
    on p.space_id = p_space_id and p.name_key = d.parent_key
  where d.parent_key is not null
  on conflict do nothing;
$$;

create function private.seed_space_categories()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.seed_categories(new.id);
  return new;
end;
$$;

create trigger spaces_seed_categories
after insert on public.spaces
for each row execute function private.seed_space_categories();

select private.seed_categories(id) from public.spaces;

create function private.system_category(
  p_space_id uuid,
  p_kind public.category_system_kind
)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select c.id from public.categories c
  where c.space_id = p_space_id and c.system_kind = p_kind;
$$;

-- ---------------------------------------------------------------------------
-- Rules
-- ---------------------------------------------------------------------------

create type public.rule_match_kind as enum ('exact', 'contains');

create table public.categorization_rules (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  match_kind public.rule_match_kind not null,
  -- A normalized label (exact) or a normalized fragment (contains).
  pattern text not null check (length(pattern) between 1 and 200),
  category_id uuid not null references public.categories (id)
    on delete cascade,
  created_by uuid references auth.users (id) on delete set null,
  hits integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint categorization_rules_unique unique (space_id, match_kind, pattern)
);

create index categorization_rules_category_id_idx
  on public.categorization_rules (category_id);

create trigger categorization_rules_set_updated_at
before update on public.categorization_rules
for each row execute function public.set_updated_at();

-- The category a new transaction gets: internal transfer, else the space
-- rules (exact label, then the longest fragment), else uncategorized.
create function private.auto_category(
  p_space_id uuid,
  p_label text,
  p_is_transfer boolean
)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    case when p_is_transfer
      then private.system_category(p_space_id, 'transfer') end,
    (select r.category_id from public.categorization_rules r
     where r.space_id = p_space_id
       and r.match_kind = 'exact'
       and r.pattern = p_label),
    (select r.category_id from public.categorization_rules r
     where r.space_id = p_space_id
       and r.match_kind = 'contains'
       and strpos(p_label, r.pattern) > 0
     order by length(r.pattern) desc, r.created_at, r.id
     limit 1),
    private.system_category(p_space_id, 'uncategorized')
  );
$$;

-- ---------------------------------------------------------------------------
-- Splits
-- ---------------------------------------------------------------------------

create type public.split_source as enum ('auto', 'manual');

create table public.transaction_splits (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.transactions (id)
    on delete cascade,
  category_id uuid not null references public.categories (id),
  amount_cents bigint not null,
  -- The space the amount counts in (the account's space until milestone 7).
  space_id uuid not null references public.spaces (id) on delete cascade,
  source public.split_source not null,
  created_at timestamptz not null default now()
);

create index transaction_splits_transaction_id_idx
  on public.transaction_splits (transaction_id);
create index transaction_splits_category_id_idx
  on public.transaction_splits (category_id);

-- ---------------------------------------------------------------------------
-- Matching after a sync
-- ---------------------------------------------------------------------------

-- Card transactions repeating a current-account transaction of the same
-- connection (same amount, booked within 3 days), one to one, closest first.
create function private.match_card_mirrors(p_connection_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  card record;
  target uuid;
begin
  for card in
    select t.id, t.amount_cents, t.booked_at
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.connection_id = p_connection_id
      and a.is_card
      and t.mirror_of is null
    order by t.booked_at, t.id
  loop
    select t.id into target
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.connection_id = p_connection_id
      and not a.is_card
      and t.amount_cents = card.amount_cents
      and abs(t.booked_at - card.booked_at) <= 3
      and not exists (
        select 1 from public.transactions m where m.mirror_of = t.id
      )
    order by abs(t.booked_at - card.booked_at), t.booked_at, t.id
    limit 1;

    if target is not null then
      update public.transactions set mirror_of = target where id = card.id;
      delete from public.transaction_splits where transaction_id = card.id;
    end if;
  end loop;
end;
$$;

-- Transfers between two accounts of a space (opposite amounts, booked
-- within 3 days), one to one, closest first.
create function private.match_transfers(p_space_id uuid)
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
    order by t.booked_at, t.id
  loop
    select t.id into target
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = p_space_id
      and not a.is_card
      and t.account_id <> debit.account_id
      and t.amount_cents = -debit.amount_cents
      and t.transfer_pair_id is null
      and t.mirror_of is null
      and abs(t.booked_at - debit.booked_at) <= 3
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

-- Matches mirrors and transfers, then gives every visible transaction of
-- the account's space a category: new ones from the rules, and paired
-- transfers still categorized automatically become internal transfers.
create function private.refresh_account_transactions(p_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts%rowtype;
begin
  select * into account from public.accounts where id = p_account_id;
  if not found then
    return;
  end if;

  if account.connection_id is not null then
    perform private.match_card_mirrors(account.connection_id);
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

  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select t.id,
    private.auto_category(
      a.owner_space_id, t.normalized_label, t.transfer_pair_id is not null
    ),
    t.amount_cents, a.owner_space_id, 'auto'
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = account.owner_space_id
    and t.mirror_of is null
    and not exists (
      select 1 from public.transaction_splits s where s.transaction_id = t.id
    );
end;
$$;

-- Same contract as before; refreshes the matching and the categories of
-- the account's space once the transactions are stored.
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
  delete from public.transactions t
  where t.account_id = p_account_id
    and t.status = 'pending'
    and (p_since is null or t.booked_at >= p_since);

  create temporary table incoming on commit drop as
  select x.*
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
    proprietary_code text
  );

  update public.transactions t
  set merchant_category_code = coalesce(
        t.merchant_category_code, i.merchant_category_code),
      bank_transaction_code = coalesce(
        t.bank_transaction_code, i.bank_transaction_code),
      proprietary_code = coalesce(t.proprietary_code, i.proprietary_code)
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
    );

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status,
    merchant_category_code, bank_transaction_code, proprietary_code
  )
  select p_account_id, i.provider_tx_id, i.fingerprint, i.booked_at,
    i.value_at, i.amount_cents, i.currency, coalesce(i.raw_label, ''),
    i.counterparty, i.status, i.merchant_category_code,
    i.bank_transaction_code, i.proprietary_code
  from pg_temp.incoming i
  on conflict do nothing;

  get diagnostics inserted = row_count;
  drop table pg_temp.incoming;

  perform private.refresh_account_transactions(p_account_id);
  return inserted;
end;
$$;

-- Categorize what milestone 2 already stored.
select private.refresh_account_transactions(id)
from public.accounts
where connection_id is not null;

-- ---------------------------------------------------------------------------
-- Access helpers
-- ---------------------------------------------------------------------------

create function public.can_see_transaction(target_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.space_members m on m.space_id = a.owner_space_id
    where t.id = target_transaction_id
      and m.user_id = (select auth.uid())
  );
$$;

revoke execute on function public.can_see_transaction(uuid) from public, anon;
grant execute on function public.can_see_transaction(uuid) to authenticated;

-- The space of a transaction the caller can see; raises otherwise.
create function private.visible_transaction_space(p_transaction_id uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result uuid;
begin
  select a.owner_space_id into result
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  join public.space_members m on m.space_id = a.owner_space_id
  where t.id = p_transaction_id
    and t.mirror_of is null
    and m.user_id = (select auth.uid());
  if result is null then
    raise exception 'transaction not found' using errcode = '42501';
  end if;
  return result;
end;
$$;

-- A category of the given space; raises otherwise.
create function private.check_space_category(
  p_space_id uuid,
  p_category_id uuid
)
returns public.categories
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.categories;
begin
  select * into result from public.categories
  where id = p_category_id and space_id = p_space_id;
  if not found then
    raise exception 'category not found in this space' using errcode = '42501';
  end if;
  return result;
end;
$$;

-- A category of a space the caller belongs to; raises otherwise.
create function private.member_category(p_category_id uuid)
returns public.categories
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.categories;
begin
  select * into result from public.categories where id = p_category_id;
  if not found or not public.is_space_member(result.space_id) then
    raise exception 'category not found' using errcode = '42501';
  end if;
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Client RPCs: categorizing
-- ---------------------------------------------------------------------------

-- Puts the whole transaction in one category. With p_learn, the normalized
-- label becomes an exact rule of the space; with p_apply_to_past, the other
-- transactions of the space with that label, still categorized
-- automatically, follow. Returns how many other transactions changed.
create function public.set_transaction_category(
  p_transaction_id uuid,
  p_category_id uuid,
  p_learn boolean default true,
  p_apply_to_past boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid := private.visible_transaction_space(p_transaction_id);
  tx public.transactions%rowtype;
  changed integer := 0;
begin
  perform private.check_space_category(target_space, p_category_id);
  select * into tx from public.transactions where id = p_transaction_id;

  delete from public.transaction_splits where transaction_id = tx.id;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  values (tx.id, p_category_id, tx.amount_cents, target_space, 'manual');

  if p_learn and tx.normalized_label <> '' then
    insert into public.categorization_rules
      (space_id, match_kind, pattern, category_id, created_by, hits)
    values (
      target_space, 'exact', tx.normalized_label, p_category_id,
      (select auth.uid()), 1
    )
    on conflict (space_id, match_kind, pattern) do update
    set category_id = excluded.category_id,
        created_by = excluded.created_by,
        hits = public.categorization_rules.hits + 1;

    if p_apply_to_past then
      update public.transaction_splits s
      set category_id = p_category_id
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where s.transaction_id = t.id
        and t.id <> tx.id
        and a.owner_space_id = target_space
        and t.normalized_label = tx.normalized_label
        and t.transfer_pair_id is null
        and s.source = 'auto'
        and s.category_id <> p_category_id
        and (select count(*) from public.transaction_splits o
             where o.transaction_id = t.id) = 1;
      get diagnostics changed = row_count;
    end if;
  end if;

  return changed;
end;
$$;

-- Splits a transaction: p_splits is [{category_id, amount_cents}, ...],
-- amounts of the transaction's sign, summing to its amount.
create function public.split_transaction(
  p_transaction_id uuid,
  p_splits jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid := private.visible_transaction_space(p_transaction_id);
  tx public.transactions%rowtype;
  part record;
  total bigint := 0;
  parts integer := 0;
begin
  select * into tx from public.transactions where id = p_transaction_id;

  for part in
    select * from jsonb_to_recordset(p_splits)
      as x (category_id uuid, amount_cents bigint)
  loop
    perform private.check_space_category(target_space, part.category_id);
    if part.amount_cents is null
      or part.amount_cents = 0
      or sign(part.amount_cents) <> sign(tx.amount_cents)
    then
      raise exception 'each part needs an amount of the transaction''s sign'
        using errcode = '22023';
    end if;
    total := total + part.amount_cents;
    parts := parts + 1;
  end loop;

  if parts = 0 or total <> tx.amount_cents then
    raise exception 'the parts must add up to the transaction amount'
      using errcode = '22023';
  end if;

  delete from public.transaction_splits where transaction_id = tx.id;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select tx.id, x.category_id, x.amount_cents, target_space, 'manual'
  from jsonb_to_recordset(p_splits) as x (category_id uuid, amount_cents bigint);
end;
$$;

-- Adds a "label contains" rule. Returns its id.
create function public.create_categorization_rule(
  p_space_id uuid,
  p_fragment text,
  p_category_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pattern text := public.normalize_label(p_fragment);
  result uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  perform private.check_space_category(p_space_id, p_category_id);
  if v_pattern = '' then
    raise exception 'the fragment has no letters' using errcode = '22023';
  end if;

  insert into public.categorization_rules
    (space_id, match_kind, pattern, category_id, created_by)
  values (p_space_id, 'contains', v_pattern, p_category_id, (select auth.uid()))
  on conflict (space_id, match_kind, pattern) do update
  set category_id = excluded.category_id, created_by = excluded.created_by
  returning id into result;
  return result;
end;
$$;

create function public.delete_categorization_rule(p_rule_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.categorization_rules r
  where r.id = p_rule_id and public.is_space_member(r.space_id);
  if not found then
    raise exception 'rule not found' using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Client RPCs: categories
-- ---------------------------------------------------------------------------

create function public.create_category(
  p_space_id uuid,
  p_parent_id uuid,
  p_name text,
  p_icon text default null,
  p_color text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  result uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  insert into public.categories
    (space_id, parent_id, name, icon, color, position, created_by)
  values (
    p_space_id, p_parent_id, btrim(p_name), p_icon, upper(p_color),
    coalesce((
      select max(c.position) + 1 from public.categories c
      where c.space_id = p_space_id
        and c.parent_id is not distinct from p_parent_id
    ), 0),
    (select auth.uid())
  )
  returning id into result;
  return result;
end;
$$;

-- Renames (a null name keeps the translated default name) and changes the
-- icon and color. System categories cannot change.
create function public.update_category(
  p_category_id uuid,
  p_name text,
  p_icon text,
  p_color text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  category public.categories := private.member_category(p_category_id);
begin
  if category.system_kind is not null then
    raise exception 'system categories cannot change' using errcode = '42501';
  end if;
  update public.categories
  set name = nullif(btrim(p_name), ''),
      icon = p_icon,
      color = upper(p_color)
  where id = p_category_id;
end;
$$;

create function public.set_category_hidden(
  p_category_id uuid,
  p_hidden boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  category public.categories := private.member_category(p_category_id);
begin
  if category.system_kind is not null then
    raise exception 'system categories cannot change' using errcode = '42501';
  end if;
  update public.categories set hidden = p_hidden where id = p_category_id;
end;
$$;

-- Orders the categories sharing a parent (null: the top level) of a space
-- as listed.
create function public.reorder_categories(
  p_space_id uuid,
  p_parent_id uuid,
  p_category_ids uuid[]
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  update public.categories c
  set position = o.ordinality - 1
  from unnest(p_category_ids) with ordinality as o (id, ordinality)
  where c.id = o.id
    and c.space_id = p_space_id
    and c.parent_id is not distinct from p_parent_id;
end;
$$;

-- Deletes a category created by a member, with its subcategories; their
-- transactions go back to automatic categorization.
create function public.delete_category(p_category_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  category public.categories := private.member_category(p_category_id);
begin
  if category.system_kind is not null or category.name_key is not null then
    raise exception 'only created categories can be deleted'
      using errcode = '42501';
  end if;

  delete from public.categorization_rules r
  using public.categories c
  where r.category_id = c.id
    and (c.id = p_category_id or c.parent_id = p_category_id);

  delete from public.transaction_splits s
  using public.categories c
  where s.category_id = c.id
    and (c.id = p_category_id or c.parent_id = p_category_id);

  delete from public.categories where id = p_category_id;

  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select t.id,
    private.auto_category(
      a.owner_space_id, t.normalized_label, t.transfer_pair_id is not null
    ),
    t.amount_cents, a.owner_space_id, 'auto'
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = category.space_id
    and t.mirror_of is null
    and not exists (
      select 1 from public.transaction_splits s where s.transaction_id = t.id
    );
end;
$$;

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

-- Visible transactions (card mirrors left out), with their category when
-- they have a single one.
create view public.v_transactions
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
  coalesce(s.manual, false) as manually_categorized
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

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke all on public.categories, public.categorization_rules,
  public.transaction_splits, public.v_transactions
from anon, authenticated;

grant select on public.categories, public.categorization_rules,
  public.transaction_splits, public.v_transactions
to authenticated;

grant select on public.categories, public.categorization_rules,
  public.transaction_splits
to service_role;

revoke execute on function
  private.check_category_parent(),
  private.seed_categories(uuid),
  private.seed_space_categories(),
  private.system_category(uuid, public.category_system_kind),
  private.auto_category(uuid, text, boolean),
  private.match_card_mirrors(uuid),
  private.match_transfers(uuid),
  private.refresh_account_transactions(uuid),
  private.visible_transaction_space(uuid),
  private.check_space_category(uuid, uuid),
  private.member_category(uuid)
from public, anon, authenticated;

revoke execute on function
  public.set_transaction_category(uuid, uuid, boolean, boolean),
  public.split_transaction(uuid, jsonb),
  public.create_categorization_rule(uuid, text, uuid),
  public.delete_categorization_rule(uuid),
  public.create_category(uuid, uuid, text, text, text),
  public.update_category(uuid, text, text, text),
  public.set_category_hidden(uuid, boolean),
  public.reorder_categories(uuid, uuid, uuid[]),
  public.delete_category(uuid)
from public, anon;

grant execute on function
  public.set_transaction_category(uuid, uuid, boolean, boolean),
  public.split_transaction(uuid, jsonb),
  public.create_categorization_rule(uuid, text, uuid),
  public.delete_categorization_rule(uuid),
  public.create_category(uuid, uuid, text, text, text),
  public.update_category(uuid, text, text, text),
  public.set_category_hidden(uuid, boolean),
  public.reorder_categories(uuid, uuid, uuid[]),
  public.delete_category(uuid)
to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.categories enable row level security;
alter table public.categorization_rules enable row level security;
alter table public.transaction_splits enable row level security;

create policy categories_select_member on public.categories
for select to authenticated
using (public.is_space_member(space_id));

create policy categorization_rules_select_member
on public.categorization_rules
for select to authenticated
using (public.is_space_member(space_id));

create policy transaction_splits_select_visible on public.transaction_splits
for select to authenticated
using (public.can_see_transaction(transaction_id));
