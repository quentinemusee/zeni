-- Shared default categories (milestone 3).
--
-- A transaction gets a signature: the counterparty name when the bank gives
-- one, else its normalized label without the words its bank puts in most
-- labels ("CARTE", "PRLV SEPA", the account holder's name...). Those words
-- are measured from the data of each bank, never listed by hand.
--
-- When a signature appears in at least two spaces, the corrections made in
-- those spaces vote (one vote per space, its latest correction) for a
-- default category, shared by every space. A space's own rules always come
-- first; a signature seen in one space only never leaves it.

-- ---------------------------------------------------------------------------
-- Signatures
-- ---------------------------------------------------------------------------

alter table public.transactions add column signature text;

create index transactions_signature_idx
  on public.transactions (signature) where signature is not null;

-- The words a bank puts in most of its labels.
create table private.label_noise (
  institution_name text not null,
  token text not null,
  primary key (institution_name, token)
);

alter table private.label_noise enable row level security;

-- A bank needs this many distinct labels before its words are measured.
create function private.noise_min_labels()
returns integer
language sql
immutable
set search_path = ''
as $$ select 50 $$;

-- A word in at least this share (in percent) of a bank's distinct labels
-- belongs to the bank, not to the merchant.
create function private.noise_min_percent()
returns integer
language sql
immutable
set search_path = ''
as $$ select 25 $$;

-- Measures the words of a bank again.
create function private.refresh_label_noise(p_institution text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.label_noise where institution_name = p_institution;

  insert into private.label_noise (institution_name, token)
  with labels as (
    select distinct t.normalized_label as label
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
      and t.mirror_of is null
      and t.normalized_label <> ''
  ),
  total as (select count(*) as n from labels)
  select p_institution, w.token
  from labels l
  cross join lateral (
    select distinct unnest(string_to_array(l.label, ' ')) as token
  ) w
  cross join total
  where total.n >= private.noise_min_labels()
  group by w.token, total.n
  having count(*) * 100 >= total.n * private.noise_min_percent();
end;
$$;

-- The signature of a transaction of a bank; null when too short to name a
-- merchant.
create function private.transaction_signature(
  p_institution text,
  p_normalized_label text,
  p_counterparty text
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when length(s.signature) >= 3 then s.signature end
  from (
    select coalesce(
      nullif(public.normalize_label(p_counterparty), ''),
      (select string_agg(w.token, ' ' order by w.position)
       from unnest(string_to_array(p_normalized_label, ' '))
         with ordinality as w (token, position)
       where w.token <> ''
         and not exists (
           select 1 from private.label_noise n
           where n.institution_name = p_institution and n.token = w.token
         ))
    ) as signature
  ) s;
$$;

-- Measures a bank's words, then updates its transactions' signatures.
-- Returns the signatures that appeared or disappeared.
create function private.refresh_signatures(p_institution text)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  changed text[];
begin
  perform private.refresh_label_noise(p_institution);

  with computed as (
    select t.id, t.signature as old_signature,
      private.transaction_signature(
        p_institution, t.normalized_label, t.counterparty
      ) as new_signature
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
  ),
  updated as (
    update public.transactions t
    set signature = x.new_signature
    from computed x
    where t.id = x.id
      and x.old_signature is distinct from x.new_signature
    returning x.old_signature, x.new_signature
  )
  select coalesce(array_agg(distinct s) filter (where s is not null), '{}')
  into changed
  from updated u
  cross join lateral (values (u.old_signature), (u.new_signature)) v (s);

  return changed;
end;
$$;

-- ---------------------------------------------------------------------------
-- Votes and shared default
-- ---------------------------------------------------------------------------

-- A signature is shared once it appears in this many spaces.
create function private.shared_min_spaces()
returns integer
language sql
immutable
set search_path = ''
as $$ select 2 $$;

-- The shared default category of a signature, as the category of
-- p_space_id with the same default name; null when there is none.
--
-- Votes: in each space, the latest correction (a manual, single-category
-- split) of a transaction with the signature, when its category is a
-- default one (created categories cannot be matched across spaces) other
-- than "transfer" and "uncategorized". Internal transfers do not vote.
-- The most voted category wins; on a tie, the one voted first.
create function private.shared_category(p_space_id uuid, p_signature text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  with votes as (
    select distinct on (s.space_id) s.space_id, c.name_key, s.created_at
    from public.transactions t
    join public.transaction_splits s on s.transaction_id = t.id
    join public.categories c on c.id = s.category_id
    where t.signature = p_signature
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and s.source = 'manual'
      and c.name_key is not null
      and c.system_kind is distinct from 'transfer'
      and c.system_kind is distinct from 'uncategorized'
      and not exists (
        select 1 from public.transaction_splits o
        where o.transaction_id = t.id and o.id <> s.id
      )
    order by s.space_id, s.created_at desc, s.id desc
  ),
  winner as (
    select v.name_key
    from votes v
    group by v.name_key
    order by count(*) desc, min(v.created_at), v.name_key
    limit 1
  )
  select c.id
  from winner w
  join public.categories c
    on c.name_key = w.name_key and c.space_id = p_space_id
  where p_signature is not null
    and not c.hidden
    and (
      select count(distinct a.owner_space_id)
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where t.signature = p_signature and t.mirror_of is null
    ) >= private.shared_min_spaces();
$$;

-- Transfer, else the space's exact rule, else its longest "contains" rule,
-- else the shared default, else "uncategorized".
create function private.auto_category(
  p_space_id uuid,
  p_label text,
  p_is_transfer boolean,
  p_signature text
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
    private.shared_category(p_space_id, p_signature),
    private.system_category(p_space_id, 'uncategorized')
  );
$$;

-- Sorts again, in every space, the automatically sorted transactions with
-- one of p_signatures.
create function private.recategorize_signatures(p_signatures text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(cardinality(p_signatures), 0) = 0 then
    return;
  end if;

  update public.transaction_splits s
  set category_id = x.category_id
  from (
    select t.id,
      private.auto_category(
        a.owner_space_id, t.normalized_label, false, t.signature
      ) as category_id
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where t.signature = any (p_signatures)
      and t.mirror_of is null
      and t.transfer_pair_id is null
  ) x
  where s.transaction_id = x.id
    and s.source = 'auto'
    and s.category_id <> x.category_id
    and not exists (
      select 1 from public.transaction_splits o
      where o.transaction_id = x.id and o.id <> s.id
    );
end;
$$;

-- ---------------------------------------------------------------------------
-- Sync and corrections use the shared default
-- ---------------------------------------------------------------------------

create or replace function private.refresh_account_transactions(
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

  -- New transactions can make a signature shared: their signatures are
  -- sorted again everywhere.
  affected := coalesce(affected, '{}') || coalesce((
    select array_agg(distinct t.signature)
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = account.owner_space_id
      and t.mirror_of is null
      and t.signature is not null
      and not exists (
        select 1 from public.transaction_splits s
        where s.transaction_id = t.id
      )
  ), '{}');

  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select t.id,
    private.auto_category(
      a.owner_space_id, t.normalized_label, t.transfer_pair_id is not null,
      t.signature
    ),
    t.amount_cents, a.owner_space_id, 'auto'
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = account.owner_space_id
    and t.mirror_of is null
    and not exists (
      select 1 from public.transaction_splits s where s.transaction_id = t.id
    );

  perform private.recategorize_signatures(affected);
end;
$$;

-- Same contract; the correction also votes for the shared default of the
-- transaction's signature.
create or replace function public.set_transaction_category(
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

  if tx.signature is not null then
    perform private.recategorize_signatures(array[tx.signature]);
  end if;

  return changed;
end;
$$;

-- Same contract; the reassigned transactions can take the shared default.
create or replace function public.delete_category(p_category_id uuid)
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
      a.owner_space_id, t.normalized_label, t.transfer_pair_id is not null,
      t.signature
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

drop function private.auto_category(uuid, text, boolean);

revoke execute on function
  private.noise_min_labels(),
  private.noise_min_percent(),
  private.refresh_label_noise(text),
  private.transaction_signature(text, text, text),
  private.refresh_signatures(text),
  private.shared_min_spaces(),
  private.shared_category(uuid, text),
  private.auto_category(uuid, text, boolean, text),
  private.recategorize_signatures(text[])
from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Backfill
-- ---------------------------------------------------------------------------

select private.recategorize_signatures(private.refresh_signatures(c.name))
from (select distinct institution_name as name from public.bank_connections) c;
