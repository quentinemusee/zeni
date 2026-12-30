-- What is recognized on an account a space does not see in full is told to
-- its owner only.
--
-- A transfer to the joint account and a repayment between members were looked
-- for in every personal account of the members, hidden ones included, and what
-- was found was told to all. Who shares an expense of a chosen amount, or
-- sends a transfer of a chosen amount to the joint account, could so read
-- whether a transfer of that amount is on an account they cannot see. Now:
--
-- * what the server says by itself rests on the accounts the space sees in
--   full, on the joint account itself (the label, the signature a member
--   already answered for) and on the agreed plan;
-- * what only a hidden account explains is asked to the owner of that account:
--   contribution_transfers gives them the transfer as `unknown`, which every
--   version of the app asks about, and settle_plan_payments tells them which
--   debt one of their transfers may have paid. Their answer (set_contribution,
--   record_settlement) is their agreement. A question rests on their own
--   accounts alone, never on those of the other member;
-- * the transfer a settlement was recognized from is given to who can read it.
--   It moves from settlements.transaction_id to settlement_transfers, and the
--   API still answers `transaction_id` on a settlement, for each reader.
--
-- What was recognized before stays: everyone has seen it.

-- ---------------------------------------------------------------------------
-- The transfer behind a settlement
-- ---------------------------------------------------------------------------

create table public.settlement_transfers (
  settlement_id uuid primary key
    references public.settlements (id) on delete cascade,
  transaction_id uuid not null
    references public.transactions (id) on delete cascade
);

create index settlement_transfers_transaction_id_idx
  on public.settlement_transfers (transaction_id);

alter table public.settlement_transfers enable row level security;

-- As long as the transaction is readable, with the rules of transactions.
create policy settlement_transfers_select_reader
on public.settlement_transfers
for select to authenticated
using (
  exists (
    select 1 from public.transactions t
    where t.id = settlement_transfers.transaction_id
  )
);

revoke all on public.settlement_transfers from anon, authenticated;
grant select on public.settlement_transfers to authenticated;

insert into public.settlement_transfers (settlement_id, transaction_id)
select x.id, x.transaction_id
from public.settlements x
where x.transaction_id is not null;

alter table public.settlements drop column transaction_id;

-- A computed field: PostgREST answers it to who selects `transaction_id` from
-- settlements, as the app does. Null when recorded by hand, or when the
-- caller cannot read the transfer.
create function public.transaction_id(p_settlement public.settlements)
returns uuid
language sql
stable
security invoker
set search_path = ''
as $$
  select x.transaction_id
  from public.settlement_transfers x
  where x.settlement_id = p_settlement.id;
$$;

revoke execute on function public.transaction_id(public.settlements)
from public, anon;
grant execute on function public.transaction_id(public.settlements)
to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Settlements
-- ---------------------------------------------------------------------------

drop function private.personal_transfer_leg(uuid, bigint, text);

-- A booked transaction that a bank gave to a personal account of p_user_id
-- that p_space_id sees in full, of p_amount, not used by a settlement yet.
create function private.personal_transfer_leg(
  p_space_id uuid,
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
  join public.account_visibilities v
    on v.account_id = a.id and v.space_id = p_space_id and v.level = 'full'
  where s.personal_owner_id = p_user_id
    and t.amount_cents = p_amount
    and t.currency = p_currency
    and t.status = 'booked'
    and t.mirror_of is null
    and t.import_id is null
    and a.connection_id is not null
    and not exists (
      select 1 from public.settlement_transfers x where x.transaction_id = t.id
    );
$$;

-- Same contract; every leg is on an account the space sees in full.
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
      p_space_id, step.from_user, -step.amount_cents, step.currency) d
    where d.booked_at >= since
      and exists (
        select 1
        from private.personal_transfer_leg(
          p_space_id, step.to_user, step.amount_cents, step.currency) c
        where abs(c.booked_at - d.booked_at) <= private.settlement_max_days()
      )
    order by d.booked_at, d.id
    limit 1;

    if leg is not null then
      with settled as (
        insert into public.settlements
          (space_id, from_user, to_user, amount_cents, currency)
        values (p_space_id, step.from_user, step.to_user, step.amount_cents,
          step.currency)
        returning id
      )
      insert into public.settlement_transfers (settlement_id, transaction_id)
      select s.id, leg from settled s;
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
        select 1 from public.settlement_transfers x
        where x.transaction_id = d.id
      )
      and exists (
        select 1
        from private.personal_transfer_leg(
          p_space_id, step.to_user, step.owed, step.currency) c
        where abs(c.booked_at - d.booked_at) <= private.settlement_max_days()
      )
    order by d.booked_at, d.id
    limit 1;

    if leg is not null then
      with settled as (
        insert into public.settlements
          (space_id, from_user, to_user, amount_cents, currency)
        select p_space_id, p.from_user, p.to_user, p.amount_cents, p.currency
        from private.settle_plan(p_space_id) p
        where p.currency = step.currency and p.to_user = step.to_user
        returning id
      )
      insert into public.settlement_transfers (settlement_id, transaction_id)
      select s.id, leg from settled s;
    end if;
  end loop;
end;
$$;

-- For the debts of a space that the caller owes or is owed, the day of the
-- last transfer of exactly that amount on their own accounts, whether the
-- space sees them or not: it may have paid the debt, they tell. The other
-- side of the transfer is not looked for, for the answer would tell what is
-- on the accounts of the other member. Nothing from before the last
-- settlement between the two: it paid something else.
create function public.settle_plan_payments(p_space_id uuid)
returns table (
  currency text,
  from_user uuid,
  to_user uuid,
  booked_on date
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.currency, p.from_user, p.to_user, paid.booked_at
  from private.settle_plan(p_space_id) p
  cross join lateral (
    select t.booked_at
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.spaces s on s.id = a.owner_space_id
    where s.personal_owner_id = (select auth.uid())
      and not a.is_card
      and t.amount_cents = case
        when p.from_user = (select auth.uid()) then -p.amount_cents
        else p.amount_cents
      end
      and t.currency = p.currency
      and t.status = 'booked'
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and not exists (
        select 1 from public.settlement_transfers x
        where x.transaction_id = t.id
      )
      and not exists (
        select 1 from public.shared_expenses e where e.transaction_id = t.id
      )
      and t.booked_at >= (
        select min(first.booked_at)
        from public.shared_expenses e
        join public.transactions first on first.id = e.transaction_id
        where e.space_id = p_space_id and e.balanced
          and first.currency = p.currency
      )
      and t.booked_at > coalesce((
        select max(x.created_at)::date
        from public.settlements x
        where x.space_id = p_space_id
          and x.currency = p.currency
          and p.from_user in (x.from_user, x.to_user)
          and p.to_user in (x.from_user, x.to_user)
      ), '-infinity')
    order by t.booked_at desc
    limit 1
  ) paid
  where public.is_space_member(p_space_id)
    and (select auth.uid()) in (p.from_user, p.to_user);
$$;

-- ---------------------------------------------------------------------------
-- Contributions
-- ---------------------------------------------------------------------------

-- The transfers to the joint account without a sender whose amount left, at
-- most three days apart, a personal account of a member that explains none
-- yet: the accounts the space sees in full when p_owner_id is null, else all
-- those of p_owner_id, for their eyes only. Not for a line a member wrote:
-- the answer tells what is on these accounts.
create function private.transfers_left_from(
  p_space_id uuid,
  p_owner_id uuid default null
)
returns table (transaction_id uuid, user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select u.transaction_id, m.user_id
  from private.unknown_transfers(p_space_id) u
  join public.transactions given on given.id = u.transaction_id
  join public.accounts joint on joint.id = given.account_id
  join public.space_members m
    on m.space_id = p_space_id
    and (p_owner_id is null or m.user_id = p_owner_id)
  where given.import_id is null
    and joint.connection_id is not null
    and (
      select count(*)
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      join public.spaces s on s.id = a.owner_space_id
      where s.personal_owner_id = m.user_id
        and t.amount_cents = -u.amount_cents
        and t.currency = given.currency
        and t.status = 'booked'
        and t.mirror_of is null
        and t.transfer_pair_id is null
        and abs(t.booked_at - u.booked_at) <= 3
        and (
          p_owner_id is not null
          or exists (
            select 1 from public.account_visibilities v
            where v.account_id = a.id
              and v.space_id = p_space_id
              and v.level = 'full'
          )
        )
        and not exists (
          select 1 from public.settlement_transfers x
          where x.transaction_id = t.id
        )
    ) > (
      select count(*)
      from public.contributions c
      join public.transactions t on t.id = c.transaction_id
      where c.user_id = m.user_id
        and t.amount_cents = u.amount_cents
        and t.currency = given.currency
        and abs(t.booked_at - u.booked_at) <= 3
    );
$$;

-- Same contract; the third step only looks in the accounts the space sees in
-- full.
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

  insert into public.contributions (transaction_id, space_id, user_id, source)
  select x.transaction_id, p_space_id, (array_agg(x.user_id))[1], 'auto'
  from private.transfers_left_from(p_space_id) x
  group by x.transaction_id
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

-- Same contract; a transfer that left an account of the caller which the
-- space does not see in full is `unknown` to them, and to them only, while a
-- plan is in force: their answer tells the others.
create or replace function public.contribution_transfers(p_space_id uuid)
returns table (
  transaction_id uuid,
  status text,
  user_id uuid,
  month date,
  exceptional boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.transaction_id,
    case when l.counted then 'known' else 'uncounted' end,
    l.user_id, l.month, l.exceptional
  from private.contribution_lines(p_space_id) l
  where public.is_space_member(p_space_id)
  union all
  select c.transaction_id, 'rejected', null, null, false
  from public.contributions c
  where c.space_id = p_space_id
    and c.source = 'rejected'
    and public.is_space_member(p_space_id)
  union all
  select asked.transaction_id, 'unknown', null::uuid, null::date, false
  from (
    select g.transaction_id
    from private.contribution_guesses(p_space_id) g
    where public.is_space_member(p_space_id)
    union
    select x.transaction_id
    from private.transfers_left_from(p_space_id, (select auth.uid())) x
    where public.is_space_member(p_space_id)
      and exists (
        select 1 from private.contribution_plan_at(
          p_space_id, private.current_budget_month(p_space_id))
      )
  ) asked;
$$;

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

revoke execute on function
  private.personal_transfer_leg(uuid, uuid, bigint, text),
  private.transfers_left_from(uuid, uuid)
from public, anon, authenticated;

revoke execute on function public.settle_plan_payments(uuid)
from public, anon;
grant execute on function public.settle_plan_payments(uuid) to authenticated;
