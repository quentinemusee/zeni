-- Shared expenses (milestone 7).
--
-- * A member marks a transaction of one of their personal current accounts
--   (or a part of it) as a shared expense of a shared space. The part leaves
--   their personal budget for the space's, and the transaction becomes
--   visible to the members of that space, alone: never its account.
-- * The part is divided between members: by default with the space's split
--   (equal parts, or percentages agreed by all), or in free amounts. The
--   shares are stored when marking, so a later change of the default does
--   not rewrite the past.
-- * In mode "common_balanced", the payer advanced the others' shares: each
--   expense records whether it creates a debt, from the mode when it was
--   marked. "ignore" refuses new markings.
-- * Settlements (a member paying another) reduce the debts: recorded by
--   hand, or recognized when a transfer between two members' accounts (or
--   from a common account to a member) equals exactly what is owed.

alter type public.space_request_kind add value 'expense_split';

-- The default split of a shared space: {user_id: percent}, summing to 100
-- over the members it names; null means equal parts.
alter table public.spaces
  add column expense_split jsonb
    check (expense_split is null or jsonb_typeof(expense_split) = 'object');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.shared_expenses (
  transaction_id uuid primary key
    references public.transactions (id) on delete cascade,
  space_id uuid not null references public.spaces (id) on delete cascade,
  -- The shared part, of the transaction's sign.
  amount_cents bigint not null check (amount_cents <> 0),
  payer_id uuid not null references auth.users (id) on delete cascade,
  -- Whether it creates a debt between members (the mode when marked).
  balanced boolean not null,
  created_at timestamptz not null default now()
);

create index shared_expenses_space_id_idx
  on public.shared_expenses (space_id);

create table public.shared_expense_shares (
  transaction_id uuid not null
    references public.shared_expenses (transaction_id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  -- Of the expense's sign; the shares add up to its amount.
  amount_cents bigint not null,
  primary key (transaction_id, user_id)
);

create table public.settlements (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  from_user uuid not null references auth.users (id) on delete cascade,
  to_user uuid not null references auth.users (id) on delete cascade,
  amount_cents bigint not null check (amount_cents > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  -- The transfer it was recognized from; null when recorded by hand.
  transaction_id uuid references public.transactions (id) on delete set null,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint settlements_two_members check (from_user <> to_user)
);

create index settlements_space_id_idx on public.settlements (space_id);
create index settlements_transaction_id_idx
  on public.settlements (transaction_id);

alter table public.shared_expenses enable row level security;
alter table public.shared_expense_shares enable row level security;
alter table public.settlements enable row level security;

create policy shared_expenses_select_member on public.shared_expenses
for select to authenticated
using (public.is_space_member(space_id));

create policy shared_expense_shares_select_member
on public.shared_expense_shares
for select to authenticated
using (
  exists (
    select 1 from public.shared_expenses e
    where e.transaction_id = shared_expense_shares.transaction_id
      and public.is_space_member(e.space_id)
  )
);

create policy settlements_select_member on public.settlements
for select to authenticated
using (public.is_space_member(space_id));

revoke all on public.shared_expenses, public.shared_expense_shares,
  public.settlements
from anon, authenticated;

grant select on public.shared_expenses, public.shared_expense_shares,
  public.settlements
to authenticated;

-- Marking, editing and unmarking change what the app shows of the
-- transaction: its version moves.
create trigger shared_expenses_bump_version
after insert or update or delete on public.shared_expenses
for each row execute function private.bump_split_transaction_version();

create trigger shared_expense_shares_bump_version
after insert or update or delete on public.shared_expense_shares
for each row execute function private.bump_split_transaction_version();

alter publication supabase_realtime add table
  public.shared_expenses,
  public.shared_expense_shares,
  public.settlements;

-- ---------------------------------------------------------------------------
-- Visibility: a shared expense is visible to the members of its space
-- ---------------------------------------------------------------------------

-- Whether the caller is a member of the space a transaction is shared in.
create function public.sees_shared_expense(p_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.shared_expenses e
    join public.space_members m on m.space_id = e.space_id
    where e.transaction_id = p_transaction_id
      and m.user_id = (select auth.uid())
  );
$$;

revoke execute on function public.sees_shared_expense(uuid)
from public, anon;
grant execute on function public.sees_shared_expense(uuid) to authenticated;

drop policy transactions_select_visible on public.transactions;
create policy transactions_select_visible on public.transactions
for select to authenticated
using (
  public.can_see_account(account_id)
  or public.sees_shared_expense(id)
);

-- The parts counted in a space are visible to its members; the other
-- parts of a shared transaction stay with its account.
drop policy transaction_splits_select_visible on public.transaction_splits;
create policy transaction_splits_select_visible on public.transaction_splits
for select to authenticated
using (
  public.can_see_transaction(transaction_id)
  or (
    public.is_space_member(space_id)
    and public.sees_shared_expense(transaction_id)
  )
);

-- Same columns, plus the space a transaction is shared in and who paid;
-- a shared expense of an account the caller cannot see belongs to the
-- shared space.
create or replace view public.v_transactions
with (security_invoker = true)
as
select
  t.id,
  t.account_id,
  coalesce(a.owner_space_id, e.space_id) as space_id,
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
  t.version,
  e.space_id as shared_space_id,
  e.payer_id as paid_by
from public.transactions t
left join public.accounts a on a.id = t.account_id
left join public.shared_expenses e on e.transaction_id = t.id
left join lateral (
  select
    count(*)::integer as split_count,
    min(x.category_id::text)::uuid as category_id,
    bool_or(x.source = 'manual') as manual
  from public.transaction_splits x
  where x.transaction_id = t.id
) s on true
where t.mirror_of is null
  and (a.id is not null or e.transaction_id is not null);

-- Same, counting the shared expenses of accounts the caller cannot see.
create or replace view public.v_budget_flows
with (security_invoker = true)
as
select
  s.id as split_id,
  s.transaction_id,
  s.space_id,
  t.booked_at,
  t.currency,
  s.amount_cents,
  s.category_id,
  coalesce(c.parent_id, c.id) as top_category_id,
  (case
    when c.system_kind = 'income' then 'income'
    when c.system_kind = 'savings' then 'savings'
    when c.system_kind = 'transfer' then
      case when pa.kind in ('savings', 'investment')
        then 'savings' else 'transfer' end
    when c.system_kind = 'uncategorized' then
      case when s.amount_cents < 0 then 'expense' else 'income' end
    else 'expense'
  end)::public.budget_flow as flow,
  pm.provision_id
from public.transaction_splits s
join public.transactions t on t.id = s.transaction_id
left join public.accounts a on a.id = t.account_id
join public.categories c on c.id = s.category_id
left join public.transactions p on p.id = t.transfer_pair_id
left join public.accounts pa on pa.id = p.account_id
left join public.provision_matches pm
  on pm.transaction_id = t.id and pm.kind <> 'rejected'
where t.mirror_of is null
  and (
    a.kind = 'checking'
    or exists (
      select 1 from public.shared_expenses e
      where e.transaction_id = t.id and e.space_id = s.space_id
    )
  );


-- ---------------------------------------------------------------------------
-- Shares
-- ---------------------------------------------------------------------------

-- p_amount divided between the current members of a shared space by its
-- default split (equal parts when it has none, or when it names none of
-- them). Rounding: each gets the floor of their exact share, then the
-- cents left go one by one to the largest remainders, ties by user id.
create function private.default_shares(p_space_id uuid, p_amount bigint)
returns table (user_id uuid, amount_cents bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with members as (
    select m.user_id,
      coalesce((s.expense_split ->> m.user_id::text)::bigint, 0) as weight
    from public.space_members m
    join public.spaces s on s.id = m.space_id
    where m.space_id = p_space_id
  ),
  weights as (
    select x.user_id,
      case when sum(x.weight) over () > 0 then x.weight else 1 end as weight
    from members x
  ),
  exact as (
    select w.user_id,
      abs(p_amount) * w.weight / (sum(w.weight) over ())::bigint as base,
      abs(p_amount) * w.weight % (sum(w.weight) over ())::bigint as remainder
    from weights w
  ),
  ranked as (
    select e.user_id, e.base,
      row_number() over (order by e.remainder desc, e.user_id) as rank,
      abs(p_amount) - (sum(e.base) over ())::bigint as left_over
    from exact e
  )
  select r.user_id,
    sign(p_amount)::bigint * (r.base + case when r.rank <= r.left_over then 1 else 0 end)
  from ranked r;
$$;

-- Checks free shares [{user_id, amount_cents}] of a shared expense: current
-- members, each at most once, of the expense's sign (or zero), adding up to
-- p_amount.
create function private.check_shares(
  p_space_id uuid,
  p_amount bigint,
  p_shares jsonb
)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  total bigint;
  people integer;
  distinct_people integer;
begin
  select coalesce(sum(x.amount_cents), 0), count(*), count(distinct x.user_id)
  into total, people, distinct_people
  from jsonb_to_recordset(p_shares) as x (user_id uuid, amount_cents bigint);

  if people = 0 or people <> distinct_people or total <> p_amount
    or exists (
      select 1
      from jsonb_to_recordset(p_shares) as x (user_id uuid, amount_cents bigint)
      where x.user_id is null
        or x.amount_cents is null
        or (x.amount_cents <> 0 and sign(x.amount_cents) <> sign(p_amount))
        or not exists (
          select 1 from public.space_members m
          where m.space_id = p_space_id and m.user_id = x.user_id
        )
    )
  then
    raise exception 'the shares must be members'' parts adding up to the expense'
      using errcode = '22023';
  end if;
end;
$$;

-- The category of p_space_id matching p_category_id of another space: the
-- same default or system category, else "uncategorized".
create function private.category_in_space(
  p_category_id uuid,
  p_space_id uuid
)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select t.id
     from public.categories c
     join public.categories t on t.space_id = p_space_id
       and (t.name_key = c.name_key or t.system_kind = c.system_kind)
     where c.id = p_category_id
     order by t.system_kind nulls last
     limit 1),
    private.system_category(p_space_id, 'uncategorized')
  );
$$;

-- ---------------------------------------------------------------------------
-- Marking
-- ---------------------------------------------------------------------------

-- A transaction of a personal current account of the caller, that can be
-- shared; raises otherwise. Returns it, with the caller's personal space.
create function private.own_shareable_transaction(
  p_transaction_id uuid,
  out tx public.transactions,
  out personal_space uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  select a.owner_space_id into personal_space
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  join public.spaces s on s.id = a.owner_space_id
  where t.id = p_transaction_id
    and s.personal_owner_id = (select auth.uid());
  if personal_space is null then
    raise exception 'transaction not found' using errcode = '42501';
  end if;
  select * into tx from public.transactions where id = p_transaction_id;
  if tx.mirror_of is not null or tx.status <> 'booked'
    or tx.transfer_pair_id is not null
    or not exists (
      select 1 from public.accounts a
      where a.id = tx.account_id and a.kind = 'checking'
    )
  then
    raise exception 'only booked expenses of a current account can be shared'
      using errcode = '22023';
  end if;
end;
$$;

-- Shares p_amount_cents (the whole transaction when null) of a transaction
-- of the caller's personal current account with the shared space
-- p_space_id, in p_category_id (of that space; the matching one when
-- null), divided by p_shares ([{user_id, amount_cents}]; the space's default
-- split when null). Sharing again replaces the previous sharing.
create function public.share_expense(
  p_transaction_id uuid,
  p_space_id uuid,
  p_amount_cents bigint default null,
  p_category_id uuid default null,
  p_shares jsonb default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  owned record;
  space public.spaces;
  shared bigint;
  personal_category uuid;
  category uuid;
begin
  select * into owned from private.own_shareable_transaction(p_transaction_id);
  select * into space from public.spaces where id = p_space_id;
  if not found or space.kind <> 'shared'
    or not public.is_space_member(p_space_id)
  then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if space.shared_expense_mode = 'ignore' then
    raise exception 'this space ignores shared expenses'
      using errcode = '22023';
  end if;

  shared := coalesce(p_amount_cents, (owned.tx).amount_cents);
  if shared = 0 or sign(shared) <> sign((owned.tx).amount_cents)
    or abs(shared) > abs((owned.tx).amount_cents)
  then
    raise exception 'the shared part must be within the transaction'
      using errcode = '22023';
  end if;

  if p_category_id is not null then
    perform private.check_space_category(p_space_id, p_category_id);
  end if;
  if p_shares is not null then
    perform private.check_shares(p_space_id, shared, p_shares);
  end if;

  -- The personal category: that of the largest personal part.
  select s.category_id into personal_category
  from public.transaction_splits s
  where s.transaction_id = (owned.tx).id and s.space_id = owned.personal_space
  order by abs(s.amount_cents) desc, s.id
  limit 1;
  personal_category := coalesce(personal_category,
    private.system_category(owned.personal_space, 'uncategorized'));
  category := coalesce(p_category_id,
    private.category_in_space(personal_category, p_space_id));

  delete from public.shared_expenses where transaction_id = (owned.tx).id;
  delete from public.transaction_splits where transaction_id = (owned.tx).id;
  if shared <> (owned.tx).amount_cents then
    insert into public.transaction_splits
      (transaction_id, category_id, amount_cents, space_id, source)
    values ((owned.tx).id, personal_category,
      (owned.tx).amount_cents - shared, owned.personal_space, 'manual');
  end if;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  values ((owned.tx).id, category, shared, p_space_id, 'manual');

  insert into public.shared_expenses
    (transaction_id, space_id, amount_cents, payer_id, balanced)
  values ((owned.tx).id, p_space_id, shared, (select auth.uid()),
    space.shared_expense_mode = 'common_balanced');

  insert into public.shared_expense_shares (transaction_id, user_id, amount_cents)
  select (owned.tx).id, x.user_id, x.amount_cents
  from jsonb_to_recordset(p_shares) as x (user_id uuid, amount_cents bigint)
  where p_shares is not null
  union all
  select (owned.tx).id, d.user_id, d.amount_cents
  from private.default_shares(p_space_id, shared) d
  where p_shares is null;
end;
$$;

-- The shared expense of a transaction, in a space the caller belongs to;
-- raises otherwise.
create function private.visible_shared_expense(p_transaction_id uuid)
returns public.shared_expenses
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.shared_expenses;
begin
  select * into result from public.shared_expenses
  where transaction_id = p_transaction_id;
  if not found or not public.is_space_member(result.space_id) then
    raise exception 'shared expense not found' using errcode = '42501';
  end if;
  return result;
end;
$$;

-- Any member changes the category of a shared expense in its space.
create function public.set_shared_expense_category(
  p_transaction_id uuid,
  p_category_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  expense public.shared_expenses :=
    private.visible_shared_expense(p_transaction_id);
begin
  perform private.check_space_category(expense.space_id, p_category_id);
  update public.transaction_splits
  set category_id = p_category_id, source = 'manual'
  where transaction_id = p_transaction_id and space_id = expense.space_id;
end;
$$;

-- The payer changes how a shared expense is divided: p_shares
-- ([{user_id, amount_cents}]), or the space's default split when null.
create function public.set_shared_expense_shares(
  p_transaction_id uuid,
  p_shares jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  expense public.shared_expenses :=
    private.visible_shared_expense(p_transaction_id);
begin
  if expense.payer_id <> (select auth.uid()) then
    raise exception 'only the payer divides an expense'
      using errcode = '42501';
  end if;
  if p_shares is not null then
    perform private.check_shares(expense.space_id, expense.amount_cents, p_shares);
  end if;
  delete from public.shared_expense_shares
  where transaction_id = p_transaction_id;
  insert into public.shared_expense_shares (transaction_id, user_id, amount_cents)
  select p_transaction_id, x.user_id, x.amount_cents
  from jsonb_to_recordset(p_shares) as x (user_id uuid, amount_cents bigint)
  where p_shares is not null
  union all
  select p_transaction_id, d.user_id, d.amount_cents
  from private.default_shares(expense.space_id, expense.amount_cents) d
  where p_shares is null;
end;
$$;

-- The payer takes an expense back: the whole transaction returns to their
-- personal space, categorized again automatically.
create function public.unshare_expense(p_transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  expense public.shared_expenses;
  personal_space uuid;
  tx public.transactions;
begin
  select * into expense from public.shared_expenses
  where transaction_id = p_transaction_id;
  if not found or expense.payer_id <> (select auth.uid()) then
    raise exception 'shared expense not found' using errcode = '42501';
  end if;
  select * into tx from public.transactions where id = p_transaction_id;
  select a.owner_space_id into personal_space
  from public.accounts a where a.id = tx.account_id;

  delete from public.shared_expenses where transaction_id = p_transaction_id;
  delete from public.transaction_splits where transaction_id = p_transaction_id;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  values (tx.id,
    private.auto_category(personal_space, tx.normalized_label, false,
      tx.signature),
    tx.amount_cents, personal_space, 'auto');
end;
$$;

-- ---------------------------------------------------------------------------
-- Categorizing a partly shared transaction: the payer's changes apply to the
-- personal part only
-- ---------------------------------------------------------------------------

create function private.shared_part(p_transaction_id uuid)
returns public.transaction_splits
language sql
stable
security definer
set search_path = ''
as $$
  select s.*
  from public.transaction_splits s
  join public.shared_expenses e
    on e.transaction_id = s.transaction_id and e.space_id = s.space_id
  where s.transaction_id = p_transaction_id;
$$;


-- Same contract; on a partly shared transaction, the personal part only.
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
  personal bigint;
begin
  perform private.check_space_category(target_space, p_category_id);
  select * into tx from public.transactions where id = p_transaction_id;

  -- A shared part stays in its space: only the personal part changes.
  personal := tx.amount_cents
    - coalesce((private.shared_part(tx.id)).amount_cents, 0);
  if personal = 0 then
    raise exception 'this expense is shared: change it from its space'
      using errcode = '22023';
  end if;
  delete from public.transaction_splits
  where transaction_id = tx.id and space_id = target_space;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  values (tx.id, p_category_id, personal, target_space, 'manual');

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

-- Same contract; on a partly shared transaction, the parts add up to the
-- personal part, and the shared one stays.
create or replace function public.split_transaction(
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
  personal bigint;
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

  personal := tx.amount_cents
    - coalesce((private.shared_part(tx.id)).amount_cents, 0);
  if parts = 0 or total <> personal then
    raise exception 'the parts must add up to the transaction amount'
      using errcode = '22023';
  end if;

  delete from public.transaction_splits
  where transaction_id = tx.id and space_id = target_space;
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select tx.id, x.category_id, x.amount_cents, target_space, 'manual'
  from jsonb_to_recordset(p_splits) as x (category_id uuid, amount_cents bigint);
end;
$$;


-- ---------------------------------------------------------------------------
-- Balance between members
-- ---------------------------------------------------------------------------

-- What each member is owed (positive) or owes (negative) in a space, per
-- currency: the payer of a balanced expense advanced the others' shares;
-- a settlement from A to B reduces what A owes B.
create function private.space_nets(p_space_id uuid)
returns table (currency text, user_id uuid, net_cents bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select x.currency, x.user_id, sum(x.cents)::bigint
  from (
    select t.currency, e.payer_id as user_id, -e.amount_cents as cents
    from public.shared_expenses e
    join public.transactions t on t.id = e.transaction_id
    where e.space_id = p_space_id and e.balanced
    union all
    select t.currency, s.user_id, s.amount_cents
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
    join public.transactions t on t.id = e.transaction_id
    where e.space_id = p_space_id and e.balanced
    union all
    select x.currency, x.from_user, x.amount_cents
    from public.settlements x where x.space_id = p_space_id
    union all
    select x.currency, x.to_user, -x.amount_cents
    from public.settlements x where x.space_id = p_space_id
  ) x
  group by x.currency, x.user_id
  having sum(x.cents) <> 0;
$$;

-- The transfers that settle a space, per currency: the largest debt pays
-- the largest credit first (ties by user id), so N members need at most
-- N - 1 transfers.
create function private.settle_plan(p_space_id uuid)
returns table (
  currency text,
  from_user uuid,
  to_user uuid,
  amount_cents bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  money text;
  creditors uuid[];
  credits bigint[];
  debtors uuid[];
  debts bigint[];
  i integer;
  j integer;
  paid bigint;
begin
  for money in
    select distinct n.currency from private.space_nets(p_space_id) n
    order by n.currency
  loop
    select array_agg(n.user_id order by n.net_cents desc, n.user_id),
      array_agg(n.net_cents order by n.net_cents desc, n.user_id)
    into creditors, credits
    from private.space_nets(p_space_id) n
    where n.currency = money and n.net_cents > 0;
    select array_agg(n.user_id order by n.net_cents, n.user_id),
      array_agg(-n.net_cents order by n.net_cents, n.user_id)
    into debtors, debts
    from private.space_nets(p_space_id) n
    where n.currency = money and n.net_cents < 0;

    i := 1;
    j := 1;
    while i <= coalesce(array_length(creditors, 1), 0)
      and j <= coalesce(array_length(debtors, 1), 0)
    loop
      paid := least(credits[i], debts[j]);
      currency := money;
      from_user := debtors[j];
      to_user := creditors[i];
      amount_cents := paid;
      return next;
      credits[i] := credits[i] - paid;
      debts[j] := debts[j] - paid;
      if credits[i] = 0 then i := i + 1; end if;
      if debts[j] = 0 then j := j + 1; end if;
    end loop;
  end loop;
end;
$$;

-- The balance of each member of a space the caller belongs to.
create function public.space_balance(p_space_id uuid)
returns table (currency text, user_id uuid, net_cents bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  return query select * from private.space_nets(p_space_id);
end;
$$;

-- The transfers that settle a space the caller belongs to.
create function public.space_settle_plan(p_space_id uuid)
returns table (
  currency text,
  from_user uuid,
  to_user uuid,
  amount_cents bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  return query select * from private.settle_plan(p_space_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

-- A member records that p_from paid p_to (both current members). Returns
-- its id.
create function public.record_settlement(
  p_space_id uuid,
  p_from uuid,
  p_to uuid,
  p_amount_cents bigint,
  p_currency text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  result uuid;
begin
  if not public.is_space_member(p_space_id)
    or not private.is_shared(p_space_id)
  then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if p_from = p_to or p_amount_cents is null or p_amount_cents <= 0
    or (select count(*) from public.space_members m
        where m.space_id = p_space_id and m.user_id in (p_from, p_to)) <> 2
  then
    raise exception 'a settlement is a positive amount between two members'
      using errcode = '22023';
  end if;
  insert into public.settlements
    (space_id, from_user, to_user, amount_cents, currency, created_by)
  values (p_space_id, p_from, p_to, p_amount_cents, p_currency,
    (select auth.uid()))
  returning id into result;
  return result;
end;
$$;

-- Deletes a settlement, by a member it involves or who recorded it.
create function public.delete_settlement(p_settlement_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.settlements x
  where x.id = p_settlement_id
    and public.is_space_member(x.space_id)
    and (select auth.uid()) in (x.from_user, x.to_user, x.created_by);
  if not found then
    raise exception 'settlement not found' using errcode = '42501';
  end if;
end;
$$;

-- A booked transaction of a personal account of p_user_id, of p_amount,
-- not used by a settlement yet.
create function private.personal_transfer_leg(
  p_user_id uuid,
  p_amount bigint,
  p_currency text
)
returns table (id uuid, booked_at date)
language sql
stable
security definer
set search_path = ''
as $$
  select t.id, t.booked_at
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  join public.spaces s on s.id = a.owner_space_id
  where s.personal_owner_id = p_user_id
    and t.amount_cents = p_amount
    and t.currency = p_currency
    and t.status = 'booked'
    and t.mirror_of is null
    and not exists (
      select 1 from public.settlements x where x.transaction_id = t.id
    );
$$;

-- How far apart (in days) the two legs of a transfer can be booked.
create function private.settlement_max_days()
returns integer
language sql
immutable
set search_path = ''
as $$ select 3 $$;

-- Recognizes the settlements of a space: a transfer that pays exactly what
-- the plan asks from one member to another, booked since the first
-- balanced expense in that currency, with its other leg on the receiver's
-- personal account; or a transfer from a common account of the space that
-- pays exactly all a member is owed.
create function private.match_settlements(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  step record;
  since date;
  leg uuid;
begin
  for step in select * from private.settle_plan(p_space_id) loop
    select min(t.booked_at) into since
    from public.shared_expenses e
    join public.transactions t on t.id = e.transaction_id
    where e.space_id = p_space_id and e.balanced
      and t.currency = step.currency;

    select d.id into leg
    from private.personal_transfer_leg(
      step.from_user, -step.amount_cents, step.currency) d
    where d.booked_at >= since
      and exists (
        select 1
        from private.personal_transfer_leg(
          step.to_user, step.amount_cents, step.currency) c
        where abs(c.booked_at - d.booked_at) <= private.settlement_max_days()
      )
    order by d.booked_at, d.id
    limit 1;

    if leg is not null then
      insert into public.settlements
        (space_id, from_user, to_user, amount_cents, currency, transaction_id)
      values (p_space_id, step.from_user, step.to_user, step.amount_cents,
        step.currency, leg);
    end if;
  end loop;

  for step in
    select p.currency, p.to_user, sum(p.amount_cents)::bigint as owed
    from private.settle_plan(p_space_id) p
    group by p.currency, p.to_user
  loop
    select min(t.booked_at) into since
    from public.shared_expenses e
    join public.transactions t on t.id = e.transaction_id
    where e.space_id = p_space_id and e.balanced
      and t.currency = step.currency;

    select d.id into leg
    from public.transactions d
    join public.accounts a on a.id = d.account_id
    where a.owner_space_id = p_space_id
      and d.amount_cents = -step.owed
      and d.currency = step.currency
      and d.status = 'booked'
      and d.mirror_of is null
      and d.booked_at >= since
      and not exists (
        select 1 from public.settlements x where x.transaction_id = d.id
      )
      and exists (
        select 1
        from private.personal_transfer_leg(
          step.to_user, step.owed, step.currency) c
        where abs(c.booked_at - d.booked_at) <= private.settlement_max_days()
      )
    order by d.booked_at, d.id
    limit 1;

    if leg is not null then
      insert into public.settlements
        (space_id, from_user, to_user, amount_cents, currency, transaction_id)
      select p_space_id, p.from_user, p.to_user, p.amount_cents, p.currency,
        leg
      from private.settle_plan(p_space_id) p
      where p.currency = step.currency and p.to_user = step.to_user;
    end if;
  end loop;
end;
$$;

-- Same contract; also recognizes the settlements of the spaces the account
-- takes part in.
create or replace function private.refresh_account_transactions(
  p_account_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_account_categories(p_account_id);
  perform private.match_provisions(a.owner_space_id)
  from public.accounts a where a.id = p_account_id;
  perform private.match_settlements(x.space_id)
  from (
    select m.space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id
    join public.space_members m on m.user_id = s.personal_owner_id
    join public.spaces shared on shared.id = m.space_id
      and shared.kind = 'shared'
    where a.id = p_account_id
    union
    select a.owner_space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id and s.kind = 'shared'
    where a.id = p_account_id
  ) x;
end;
$$;

-- ---------------------------------------------------------------------------
-- Default split, agreed by all
-- ---------------------------------------------------------------------------

-- Asks to divide the space's shared expenses by p_split ({user_id:
-- percent} over current members, integers summing to 100), or in equal
-- parts when null.
create function public.set_expense_split(p_space_id uuid, p_split jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_shared(p_space_id) then
    raise exception 'a personal space shares no expense'
      using errcode = '22023';
  end if;
  if p_split is not null and (
    jsonb_typeof(p_split) <> 'object'
    or exists (
      select 1 from jsonb_each(p_split) x
      where jsonb_typeof(x.value) <> 'number'
        or (x.value #>> '{}') !~ '^[0-9]+$'
        or not exists (
          select 1 from public.space_members m
          where m.space_id = p_space_id and m.user_id::text = x.key
        )
    )
    or (select sum((x.value #>> '{}')::integer) from jsonb_each(p_split) x)
      is distinct from 100
  ) then
    raise exception 'the split gives members whole percents adding up to 100'
      using errcode = '22023';
  end if;
  perform private.request_change(p_space_id, 'expense_split',
    jsonb_build_object('split', p_split));
end;
$$;

-- ---------------------------------------------------------------------------
-- Requests: the default split is a shared setting
-- ---------------------------------------------------------------------------

-- Same contract, with the default split.
create or replace function private.request_previous(
  p_space_id uuid,
  p_kind public.space_request_kind,
  p_payload jsonb
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  case p_kind
  when 'combined_view' then
    select jsonb_build_object('enabled', s.combined_view) into result
    from public.spaces s where s.id = p_space_id;
  when 'expense_mode' then
    select jsonb_build_object('mode', s.shared_expense_mode) into result
    from public.spaces s where s.id = p_space_id;
  when 'expense_split' then
    select jsonb_build_object('split', s.expense_split) into result
    from public.spaces s where s.id = p_space_id;
  when 'budget' then
    select jsonb_build_object(
      'category_id', b.category_id,
      'amount_cents', v.amount_cents,
      'rollover', v.rollover,
      'currency', b.currency
    ) into result
    from public.budgets b
    cross join lateral (
      select bv.amount_cents, bv.rollover
      from public.budget_versions bv
      where bv.budget_id = b.id
        and bv.valid_from <= private.current_budget_month(p_space_id)
      order by bv.valid_from desc
      limit 1
    ) v
    where b.space_id = p_space_id
      and b.category_id is not distinct from
        (p_payload ->> 'category_id')::uuid
      and v.amount_cents is not null;
    result := coalesce(result, jsonb_build_object(
      'category_id', p_payload -> 'category_id', 'deleted', true,
      'currency', private.space_currency(p_space_id)));
  when 'provision' then
    select jsonb_build_object(
      'provision_id', p.id,
      'name', p.name,
      'amount_cents', p.amount_cents,
      'currency', p.currency,
      'category_id', p.category_id,
      'due_dates', (
        select jsonb_agg(make_date(2000, d.due_month, d.due_day)
          order by d.due_month)
        from public.provision_due_dates d where d.provision_id = p.id
      )
    ) into result
    from public.provisions p
    where p.id = (p_payload ->> 'provision_id')::uuid
      and p.space_id = p_space_id;
  when 'rule' then
    select jsonb_build_object(
      'pattern', r.pattern, 'category_id', r.category_id
    ) into result
    from public.categorization_rules r
    where r.id = (p_payload ->> 'rule_id')::uuid
      and r.space_id = p_space_id;
  end case;
  return result;
end;
$$;

-- Same contract, with the default split.
create or replace function private.apply_payload(
  p_space_id uuid,
  p_kind public.space_request_kind,
  p_payload jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  deleted boolean := coalesce((p_payload ->> 'deleted')::boolean, false);
  target uuid;
  due_dates date[];
begin
  case p_kind
  when 'combined_view' then
    update public.spaces
    set combined_view = (p_payload ->> 'enabled')::boolean
    where id = p_space_id;
  when 'expense_mode' then
    update public.spaces
    set shared_expense_mode =
      (p_payload ->> 'mode')::public.shared_expense_mode
    where id = p_space_id;
  when 'expense_split' then
    update public.spaces
    set expense_split = case
      when jsonb_typeof(p_payload -> 'split') = 'object'
        then p_payload -> 'split' end
    where id = p_space_id;
  when 'budget' then
    if deleted then
      select b.id into target from public.budgets b
      where b.space_id = p_space_id
        and b.category_id is not distinct from
          (p_payload ->> 'category_id')::uuid;
      if target is not null then
        perform private.delete_budget_now(target);
      end if;
      return null;
    end if;
    perform private.set_budget_now(
      p_space_id,
      (p_payload ->> 'category_id')::uuid,
      (p_payload ->> 'amount_cents')::bigint,
      coalesce((p_payload ->> 'rollover')::boolean, false)
    );
  when 'provision' then
    target := (p_payload ->> 'provision_id')::uuid;
    if deleted then
      if exists (select 1 from public.provisions where id = target) then
        perform private.delete_provision_now(target);
      end if;
      return null;
    end if;
    select array_agg(d::date) into due_dates
    from jsonb_array_elements_text(p_payload -> 'due_dates') d;
    if exists (
      select 1 from public.provisions
      where id = target and space_id = p_space_id
    ) then
      perform private.update_provision_now(
        target, p_payload ->> 'name', (p_payload ->> 'amount_cents')::bigint,
        (p_payload ->> 'category_id')::uuid, due_dates,
        (p_payload ->> 'source_transaction_id')::uuid
      );
      return null;
    end if;
    return private.create_provision_now(
      p_space_id, p_payload ->> 'name', (p_payload ->> 'amount_cents')::bigint,
      (p_payload ->> 'category_id')::uuid, due_dates,
      (p_payload ->> 'source_transaction_id')::uuid
    );
  when 'rule' then
    if deleted then
      if exists (
        select 1 from public.categorization_rules
        where id = (p_payload ->> 'rule_id')::uuid
      ) then
        perform private.delete_categorization_rule_now(
          (p_payload ->> 'rule_id')::uuid);
      end if;
      return null;
    end if;
    return private.create_categorization_rule_now(
      p_space_id, p_payload ->> 'pattern', (p_payload ->> 'category_id')::uuid
    );
  end case;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function
  private.default_shares(uuid, bigint),
  private.check_shares(uuid, bigint, jsonb),
  private.category_in_space(uuid, uuid),
  private.own_shareable_transaction(uuid),
  private.visible_shared_expense(uuid),
  private.shared_part(uuid),
  private.space_nets(uuid),
  private.settle_plan(uuid),
  private.personal_transfer_leg(uuid, bigint, text),
  private.settlement_max_days(),
  private.match_settlements(uuid)
from public, anon, authenticated;

revoke execute on function
  public.share_expense(uuid, uuid, bigint, uuid, jsonb),
  public.set_shared_expense_category(uuid, uuid),
  public.set_shared_expense_shares(uuid, jsonb),
  public.unshare_expense(uuid),
  public.space_balance(uuid),
  public.space_settle_plan(uuid),
  public.record_settlement(uuid, uuid, uuid, bigint, text),
  public.delete_settlement(uuid),
  public.set_expense_split(uuid, jsonb)
from public, anon;

grant execute on function
  public.share_expense(uuid, uuid, bigint, uuid, jsonb),
  public.set_shared_expense_category(uuid, uuid),
  public.set_shared_expense_shares(uuid, jsonb),
  public.unshare_expense(uuid),
  public.space_balance(uuid),
  public.space_settle_plan(uuid),
  public.record_settlement(uuid, uuid, uuid, bigint, text),
  public.delete_settlement(uuid),
  public.set_expense_split(uuid, jsonb)
to authenticated;
