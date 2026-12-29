-- A line written by a member is no evidence.
--
-- A member can type or import any line into an account of a space they belong
-- to. What the server recognizes by itself across the accounts of several
-- people must therefore rest on what a bank gave: a transaction of an account
-- linked to a bank, that no file brought (import_id is null). Otherwise a
-- member who invents lines reads, in what is recognized, what another member
-- hides, or changes what other users see:
--
-- * a transfer to the joint account is looked for in the personal accounts of
--   the members only when a bank gave it;
-- * the two sides of a settlement are transactions a bank gave;
-- * only what a bank gave votes for the shared default category of a
--   signature, and proves that several spaces have it;
-- * a line from a file is the other side of a card payment only for a card of
--   its own space.
--
-- Lines from a file and accounts kept by hand stay open to what a member says
-- by hand (set_contribution, record_settlement, set_transaction_category),
-- and still receive the shared default categories.
--
-- Also: a project stops following an account that leaves its space, so that
-- contribution_need, which runs as its owner, no longer reads the balance of
-- an account the space cannot see.

-- ---------------------------------------------------------------------------
-- Contributions
-- ---------------------------------------------------------------------------

-- Same contract; the third step only looks in the personal accounts for a
-- transfer that a bank gave.
create or replace function private.match_contributions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_shared(p_space_id) then
    return;
  end if;

  -- What turned out not to be a transfer to the space.
  delete from public.contributions c
  using public.transactions t
  join public.accounts a on a.id = t.account_id
  where c.space_id = p_space_id
    and t.id = c.transaction_id
    and (
      a.owner_space_id <> p_space_id
      or t.mirror_of is not null
      or t.transfer_pair_id is not null
    );

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, told.user_id,
    case when told.user_id is null then 'rejected' else 'auto' end
      ::public.contribution_source
  from private.unknown_transfers(p_space_id) u
  cross join lateral (
    select c.user_id, c.source
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id
    where c.space_id = p_space_id
      and c.source <> 'auto'
      and t.signature = u.signature
    order by c.created_at desc, c.transaction_id
    limit 1
  ) told
  where told.source = 'rejected'
    or exists (
      select 1 from public.space_members m
      where m.space_id = p_space_id and m.user_id = told.user_id
    );

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, (array_agg(m.user_id))[1], 'auto'
  from private.unknown_transfers(p_space_id) u
  join public.space_members m on m.space_id = p_space_id
  join public.profiles p on p.id = m.user_id
  cross join lateral (
    select public.normalize_label(p.display_name) as name
  ) n
  where length(n.name) >= 3
    and not exists (
      select 1 from regexp_split_to_table(n.name, ' ') as word
      where strpos(u.label, concat(' ', word, ' ')) = 0
    )
  group by u.transaction_id
  having count(*) = 1;

  -- The answer tells what left accounts the space may not see: a line a
  -- member wrote must not ask.
  insert into public.contributions (transaction_id, space_id, user_id, source)
  select u.transaction_id, p_space_id, (array_agg(x.user_id))[1], 'auto'
  from private.unknown_transfers(p_space_id) u
  join public.transactions given on given.id = u.transaction_id
  join public.accounts joint on joint.id = given.account_id
  cross join lateral (
    select m.user_id
    from public.space_members m
    where m.space_id = p_space_id
      and (
        select count(*)
        from public.transactions t
        join public.accounts a on a.id = t.account_id
        join public.spaces s on s.id = a.owner_space_id
        where s.personal_owner_id = m.user_id
          and t.amount_cents = -u.amount_cents
          and t.currency = private.space_currency(p_space_id)
          and t.status = 'booked'
          and t.mirror_of is null
          and t.transfer_pair_id is null
          and abs(t.booked_at - u.booked_at) <= 3
          and not exists (
            select 1 from public.settlements x where x.transaction_id = t.id
          )
      ) > (
        select count(*)
        from public.contributions c
        join public.transactions t on t.id = c.transaction_id
        where c.user_id = m.user_id
          and t.amount_cents = u.amount_cents
          and abs(t.booked_at - u.booked_at) <= 3
      )
  ) x
  where given.import_id is null
    and joint.connection_id is not null
  group by u.transaction_id
  having count(*) = 1;

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select distinct on (g.user_id) g.transaction_id, p_space_id, g.user_id,
    'auto'
  from (
    select x.*, count(*) over (partition by x.transaction_id) as people
    from private.contribution_guesses(p_space_id) x
  ) g
  where g.people = 1
  order by g.user_id, g.booked_at, g.transaction_id;

  -- A reminder that stays must not cost the transactions.
  begin
    perform private.forget_contribution_reminders(p_space_id);
  exception when others then
    raise warning 'contribution reminders not removed: %', sqlstate;
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

-- A booked transaction that a bank gave to a personal account of p_user_id,
-- of p_amount, not used by a settlement yet.
create or replace function private.personal_transfer_leg(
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
    and t.import_id is null
    and a.connection_id is not null
    and not exists (
      select 1 from public.settlements x where x.transaction_id = t.id
    );
$$;

-- Same contract; the transfer from a common account is one a bank gave, as
-- the legs on the personal accounts are.
create or replace function private.match_settlements(p_space_id uuid)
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
      and d.import_id is null
      and a.connection_id is not null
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

-- ---------------------------------------------------------------------------
-- Shared default categories
-- ---------------------------------------------------------------------------

-- Same contract; only the transactions a bank gave vote, and tell in how many
-- spaces a signature appears. A line from a file may still take the default.
create or replace function private.shared_category(
  p_space_id uuid,
  p_signature text
)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  with votes as (
    select distinct on (s.space_id) s.space_id, c.name_key, s.created_at
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.transaction_splits s on s.transaction_id = t.id
    join public.categories c on c.id = s.category_id
    where t.signature = p_signature
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.import_id is null
      and a.connection_id is not null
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
    order by count(*) desc, max(v.created_at), v.name_key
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
      where t.signature = p_signature
        and t.mirror_of is null
        and t.import_id is null
        and a.connection_id is not null
    ) >= private.shared_min_spaces();
$$;

-- Sort again the signatures someone corrected: the votes of lines no bank
-- gave count no more.
select private.recategorize_signatures(
  coalesce(array_agg(distinct t.signature), '{}'))
from public.transactions t
join public.transaction_splits s on s.transaction_id = t.id
where s.source = 'manual' and t.signature is not null;

-- ---------------------------------------------------------------------------
-- Card mirrors
-- ---------------------------------------------------------------------------

-- Same contract; a line from a file is the other side of a card payment only
-- when the card is in the same space: its members wrote it.
create or replace function private.match_card_mirrors(p_connection_id uuid)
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
    select t.id, t.amount_cents, t.booked_at, a.owner_space_id
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where private.fed_by(a.id, p_connection_id)
      and a.is_card
      and t.mirror_of is null
    order by t.booked_at, t.id
  loop
    select t.id into target
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where private.fed_by(a.id, p_connection_id)
      and not a.is_card
      and t.amount_cents = card.amount_cents
      and abs(t.booked_at - card.booked_at) <= 3
      and (t.import_id is null or a.owner_space_id = card.owner_space_id)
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

-- ---------------------------------------------------------------------------
-- A project and the account it follows
-- ---------------------------------------------------------------------------

-- Same contract; the projects of the space the account leaves stop following
-- it.
create or replace function private.move_account(p_account_id uuid, p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.account_visibilities where account_id = p_account_id;
  delete from public.provision_matches pm
  using public.transactions t
  where t.id = pm.transaction_id and t.account_id = p_account_id;
  update public.savings_goals set account_id = null
  where account_id = p_account_id and space_id <> p_space_id;

  update public.transaction_splits s
  set space_id = p_space_id, category_id = target.id
  from public.transactions t,
    public.categories c,
    public.categories target
  where t.id = s.transaction_id
    and t.account_id = p_account_id
    and s.source = 'manual'
    and c.id = s.category_id
    and c.name_key is not null
    and target.space_id = p_space_id
    and target.name_key = c.name_key;

  delete from public.transaction_splits s
  using public.transactions t
  where t.id = s.transaction_id
    and t.account_id = p_account_id
    and s.space_id <> p_space_id;

  update public.accounts set owner_space_id = p_space_id
  where id = p_account_id;

  perform private.refresh_account_transactions(p_account_id);
end;
$$;

-- Same contract; a project only counts the balance of an account of its own
-- space.
create or replace function public.savings_goal_progress(p_space_id uuid, p_month date)
returns table (
  goal_id uuid,
  kind public.savings_goal_kind,
  name text,
  currency text,
  target_cents bigint,
  due_on date,
  account_id uuid,
  saved_cents bigint,
  months_left integer,
  monthly_effort_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day
    from public.spaces s where s.id = p_space_id
  ),
  summary as (
    select * from public.month_summary(p_space_id, p_month)
  ),
  goals as (
    select
      g.*,
      case
        when g.kind = 'monthly' then coalesce(
          (select x.saved_cents from summary x where x.currency = g.currency),
          0
        )
        when g.account_id is not null then coalesce(a.balance_cents, 0)
        else g.saved_cents
      end as progress_cents,
      case when g.kind = 'project' then greatest(
        (
          (extract(year from public.budget_month_of(g.due_on, sp.start_day))
            - extract(year from p_month)) * 12
          + extract(month from public.budget_month_of(g.due_on, sp.start_day))
          - extract(month from p_month)
        )::integer + 1,
        0
      ) end as left_months
    from public.savings_goals g
    cross join space sp
    left join public.accounts a
      on a.id = g.account_id and a.owner_space_id = g.space_id
    where g.space_id = p_space_id
  )
  select
    g.id,
    g.kind,
    g.name,
    g.currency,
    g.target_cents,
    g.due_on,
    g.account_id,
    g.progress_cents,
    g.left_months,
    case when g.kind = 'project' then ceil(
      greatest(g.target_cents - g.progress_cents, 0)::numeric
      / greatest(g.left_months, 1)
    )::bigint end
  from goals g
  order by g.kind, g.due_on, g.created_at, g.id;
$$;

-- The projects that still follow an account that left their space.
update public.savings_goals g
set account_id = null
from public.accounts a
where a.id = g.account_id and a.owner_space_id <> g.space_id;

-- ---------------------------------------------------------------------------
-- Merging an account that holds lines from a file
-- ---------------------------------------------------------------------------

-- Same contract; the imports of the merged account go to p_into with their
-- lines, instead of leaving them as if a bank had given them.
create or replace function private.merge_account(p_account_id uuid, p_into uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
  target public.accounts;
begin
  select * into account from public.accounts where id = p_account_id;
  select * into target from public.accounts where id = p_into;

  -- Pending transactions are fetched again by the next sync.
  delete from public.transactions
  where account_id = account.id and status = 'pending';

  delete from public.transactions d
  using public.transactions k
  where d.account_id = account.id
    and k.account_id = target.id
    and d.provider_tx_id is not null
    and k.provider_tx_id = d.provider_tx_id;

  with ranked as (
    select d.id, d.status, d.booked_at, d.amount_cents, d.currency,
      d.raw_label,
      row_number() over (
        partition by d.status, d.booked_at, d.amount_cents, d.currency,
          d.raw_label
        order by d.created_at, d.id
      ) as n
    from public.transactions d
    where d.account_id = account.id
  ),
  counted as (
    select r.*, (
      select count(*) from public.transactions k
      where k.account_id = target.id
        and k.status = r.status
        and k.booked_at = r.booked_at
        and k.amount_cents = r.amount_cents
        and k.currency = r.currency
        and k.raw_label = r.raw_label
    ) as present
    from ranked r
  )
  -- Same fingerprint as a sync of the target would give (see sync.ts).
  update public.transactions u
  set account_id = target.id,
      fingerprint = encode(sha256(convert_to(concat_ws('|',
        target.id, c.status, to_char(c.booked_at, 'YYYY-MM-DD'), c.amount_cents, c.currency,
        c.raw_label, c.n - 1), 'UTF8')), 'hex')
  from counted c
  where u.id = c.id and c.n > c.present;

  delete from public.transactions where account_id = account.id;

  insert into public.account_sources (
    connection_id, provider_account_ref, provider_account_uid, account_id,
    owner_id
  )
  select account.connection_id, account.provider_account_ref,
    account.provider_account_uid, target.id, c.owner_id
  from public.bank_connections c
  where c.id = account.connection_id;

  if account.balance_at is not null
    and (target.balance_at is null or account.balance_at > target.balance_at)
  then
    update public.accounts
    set balance_cents = account.balance_cents,
        balance_type = account.balance_type,
        balance_at = account.balance_at,
        expected_balance_cents = account.expected_balance_cents
    where id = target.id;
  end if;
  update public.accounts
  set currency = coalesce(target.currency, account.currency)
  where id = target.id;

  update public.savings_goals set account_id = target.id
  where account_id = account.id and space_id = target.owner_space_id;

  -- The lines a file brought keep their import: the members of the space see
  -- who brought them and can take them back, and they stay lines no bank gave.
  update public.account_imports set account_id = target.id
  where account_id = account.id;

  delete from public.accounts where id = account.id;
  perform private.refresh_account_transactions(target.id);
end;
$$;
