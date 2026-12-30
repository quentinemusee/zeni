-- Several currencies, without conversion.
--
-- * A space has a main currency: the one its budgets, its monthly savings
--   goal, its provisions and its contributions are in. It follows the
--   currency of most of its current accounts (EUR without any) until a member
--   chooses one, or until the space plans something: what is planned never
--   changes currency by itself. In a shared space the choice is a shared
--   setting, agreed like the others. Choosing another one keeps every amount
--   and changes its currency: nothing is converted. Contributions change from
--   the next month, what was asked and paid until then stays; a project keeps
--   its currency for good.
-- * What the month spent in another currency is no longer left out silently:
--   `uncounted_spending` gives it, by currency.
-- * A transfer to a joint account in another currency pays no share:
--   `contribution_transfers` tells it as not counted.
-- * Two transactions are paired as a transfer, and a transaction is linked
--   to a provision, by themselves only in the same currency.
-- * The limit of the large expenses is an amount in the main currency of the
--   space of the account: an expense in another currency is not compared
--   with it.

alter type public.space_request_kind add value 'main_currency';

-- ---------------------------------------------------------------------------
-- The main currency of a space
-- ---------------------------------------------------------------------------

alter table public.spaces
  add column main_currency text not null default 'EUR'
    check (main_currency ~ '^[A-Z]{3}$'),
  -- Whether a member chose it; it follows the current accounts otherwise.
  add column main_currency_chosen boolean not null default false;

-- What the currency of a space was guessed to be at each call until now.
update public.spaces s
set main_currency = guessed.currency
from (
  select distinct on (a.owner_space_id) a.owner_space_id, a.currency
  from public.accounts a
  where a.kind = 'checking'
  group by a.owner_space_id, a.currency
  order by a.owner_space_id, count(*) desc, a.currency
) guessed
where guessed.owner_space_id = s.id and s.main_currency <> guessed.currency;

-- The currency a space planned in, null when it planned nothing: its budgets,
-- its monthly savings goal, its provisions and its contributions, even stopped
-- since. When it planned in several, the one most plans are in, its main
-- currency first. A project has a currency of its own and tells nothing.
create function private.planned_currency(p_space_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select x.currency
  from (
    select b.currency from public.budgets b where b.space_id = p_space_id
    union all
    select g.currency from public.savings_goals g
    where g.space_id = p_space_id and g.kind = 'monthly'
    union all
    select p.currency from public.provisions p where p.space_id = p_space_id
    union all
    -- One vote, however often the shares were agreed again.
    select distinct c.currency from public.contribution_plans c
    where c.space_id = p_space_id and c.currency is not null
  ) x
  join public.spaces s on s.id = p_space_id
  group by x.currency, s.main_currency
  order by count(*) desc, x.currency = s.main_currency desc, x.currency
  limit 1;
$$;

-- A space that planned something keeps the currency of its plans: nothing
-- planned changes currency with this migration, unless a space had planned in
-- several.
update public.spaces s
set main_currency = planned.currency
from (
  select x.id, private.planned_currency(x.id) as currency
  from public.spaces x
) planned
where planned.id = s.id and s.main_currency <> planned.currency;

-- The currency most current accounts of the space use, EUR without any. When
-- several currencies have as many accounts, the main currency stays if it is
-- one of them.
create function private.majority_currency(p_space_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select a.currency from public.accounts a
     join public.spaces s on s.id = a.owner_space_id
     where a.owner_space_id = p_space_id and a.kind = 'checking'
     group by a.currency, s.main_currency
     order by count(*) desc, a.currency = s.main_currency desc, a.currency
     limit 1),
    'EUR'
  );
$$;

-- The contributions of a space are in its main currency from the next budget
-- month. The months until this one keep the currency they were asked in: what
-- the members already paid must not become missing.
create function private.contributions_in_main_currency(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  wanted text := private.space_currency(p_space_id);
  this_month date := private.current_budget_month(p_space_id);
begin
  update public.contribution_plans c set currency = wanted
  where c.space_id = p_space_id
    and c.valid_from > this_month
    and c.currency <> wanted;

  insert into public.contribution_plans (space_id, valid_from, mode,
    need_cents, computed_cents, currency, due_day, shares)
  select p_space_id, (this_month + interval '1 month')::date, c.mode,
    c.need_cents, c.computed_cents, wanted, c.due_day, c.shares
  from private.contribution_plan_at(p_space_id, this_month) c
  where c.currency <> wanted
    and not exists (
      select 1 from public.contribution_plans x
      where x.space_id = p_space_id and x.valid_from > this_month
    );
end;
$$;

-- What a space plans is in its main currency: the amounts stay, nothing is
-- converted. A project keeps its own currency: nothing tells one that no
-- longer follows an account in another currency from the others, and what is
-- set aside for it did not change.
create function private.plan_in_main_currency()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.budgets b set currency = new.main_currency
  where b.space_id = new.id and b.currency <> new.main_currency;
  update public.savings_goals g set currency = new.main_currency
  where g.space_id = new.id and g.kind = 'monthly'
    and g.currency <> new.main_currency;
  update public.provisions p set currency = new.main_currency
  where p.space_id = new.id and p.currency <> new.main_currency;
  perform private.contributions_in_main_currency(new.id);
  return null;
end;
$$;

create trigger spaces_plan_in_main_currency
after update of main_currency on public.spaces
for each row
when (old.main_currency is distinct from new.main_currency)
execute function private.plan_in_main_currency();

-- What a space planned in another currency than most of its plans, while its
-- currency was guessed at each call.
update public.budgets b set currency = s.main_currency
from public.spaces s
where s.id = b.space_id and b.currency <> s.main_currency;
update public.savings_goals g set currency = s.main_currency
from public.spaces s
where s.id = g.space_id and g.kind = 'monthly'
  and g.currency <> s.main_currency;
update public.provisions p set currency = s.main_currency
from public.spaces s
where s.id = p.space_id and p.currency <> s.main_currency;
-- A space nobody chose a currency for follows its current accounts, as long
-- as it planned nothing: a plan never changes currency by itself.
create function private.follow_accounts_currency()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  spaces uuid[];
begin
  if tg_op = 'INSERT' then
    spaces := array[new.owner_space_id];
  elsif tg_op = 'DELETE' then
    spaces := array[old.owner_space_id];
  else
    spaces := array[old.owner_space_id, new.owner_space_id];
  end if;
  update public.spaces s
  set main_currency = private.majority_currency(s.id)
  where s.id = any (spaces)
    and not s.main_currency_chosen
    and s.main_currency <> private.majority_currency(s.id)
    and private.planned_currency(s.id) is null;
  return null;
end;
$$;

create trigger accounts_follow_currency_inserted
after insert on public.accounts
for each row execute function private.follow_accounts_currency();
create trigger accounts_follow_currency_updated
after update of owner_space_id, kind, currency on public.accounts
for each row execute function private.follow_accounts_currency();
create trigger accounts_follow_currency_deleted
after delete on public.accounts
for each row execute function private.follow_accounts_currency();

-- Same contract: the main currency of the space, EUR for an unknown space.
create or replace function private.space_currency(p_space_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select s.main_currency from public.spaces s where s.id = p_space_id),
    'EUR'
  );
$$;

select private.contributions_in_main_currency(s.id) from public.spaces s;

-- Same contract; a project without an account keeps the currency it has.
create or replace function public.update_project(
  p_project_id uuid,
  p_name text,
  p_target_cents bigint,
  p_due_on date,
  p_account_id uuid default null,
  p_saved_cents bigint default 0
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project public.savings_goals;
  project_currency text;
begin
  select * into project from public.savings_goals
  where id = p_project_id and kind = 'project';
  if not found or not public.is_space_member(project.space_id) then
    raise exception 'project not found' using errcode = '42501';
  end if;
  project_currency := private.project_currency(
    project.space_id, p_name, p_target_cents, p_due_on, p_account_id,
    p_saved_cents
  );
  if p_account_id is null then
    project_currency := project.currency;
  end if;
  update public.savings_goals
  set name = btrim(p_name),
      target_cents = p_target_cents,
      currency = project_currency,
      due_on = p_due_on,
      account_id = p_account_id,
      saved_cents = p_saved_cents
  where id = p_project_id;
end;
$$;

-- Gives a space exactly this currency, chosen by a member or following its
-- current accounts. The caller finds what the accounts give: undoing a change
-- must give back what was there, not what they would give now.
create function private.set_space_currency_now(
  p_space_id uuid,
  p_currency text,
  p_chosen boolean
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.spaces s
  set main_currency = p_currency, main_currency_chosen = p_chosen
  where s.id = p_space_id;
$$;

-- Chooses the main currency of a space of the caller (ISO 4217); null lets it
-- follow the current accounts again. A personal space changes at once; in a
-- shared space the other members agree first, as for every shared setting.
create function public.set_space_currency(p_space_id uuid, p_currency text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  payload jsonb;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  if p_currency is not null and p_currency !~ '^[A-Z]{3}$' then
    raise exception 'a currency is three capital letters'
      using errcode = '22023';
  end if;
  payload := jsonb_build_object(
    'currency', coalesce(p_currency, private.majority_currency(p_space_id)),
    'chosen', p_currency is not null);
  if private.is_shared(p_space_id) then
    perform private.request_change(p_space_id, 'main_currency', payload);
  else
    perform private.set_space_currency_now(
      p_space_id, payload ->> 'currency', p_currency is not null);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Requests: the main currency is a shared setting
-- ---------------------------------------------------------------------------

-- Same contract, with the main currency.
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
  when 'contribution_plan' then
    select case when p.mode is null then null else jsonb_build_object(
      'mode', p.mode,
      'need_cents', p.need_cents,
      'computed_cents', p.computed_cents,
      'currency', p.currency,
      'due_day', p.due_day,
      'shares', p.shares
    ) end into result
    from public.contribution_plans p
    where p.space_id = p_space_id
    order by p.valid_from desc
    limit 1;
    result := coalesce(result, '{"deleted": true}');
  when 'main_currency' then
    select jsonb_build_object(
      'currency', s.main_currency, 'chosen', s.main_currency_chosen
    ) into result
    from public.spaces s where s.id = p_space_id;
  end case;
  return result;
end;
$$;

-- Same contract, with the main currency ({currency, chosen}): the one the
-- members read in the request, or the one it replaced when it is undone.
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
  when 'contribution_plan' then
    perform private.set_contribution_plan_now(p_space_id, p_payload);
  when 'main_currency' then
    perform private.set_space_currency_now(
      p_space_id, p_payload ->> 'currency',
      coalesce((p_payload ->> 'chosen')::boolean, true));
  end case;
  return null;
end;
$$;

-- Same contract; a plan is in the main currency of the space the day it is
-- applied, whatever the currency it was proposed or replaced in. It waits for
-- the next month when this one was asked in another currency.
create or replace function private.set_contribution_plan_now(
  p_space_id uuid,
  p_payload jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  deleted boolean := coalesce((p_payload ->> 'deleted')::boolean, false);
  starts date := private.contribution_start(
    p_space_id, (p_payload ->> 'due_day')::integer, current_date);
  this_month date := private.current_budget_month(p_space_id);
begin
  if starts = this_month and exists (
    select 1 from private.contribution_plan_at(p_space_id, this_month) p
    where p.currency <> private.space_currency(p_space_id)
  ) then
    starts := (this_month + interval '1 month')::date;
  end if;
  delete from public.contribution_plans
  where space_id = p_space_id and valid_from >= starts;

  if deleted then
    insert into public.contribution_plans (space_id, valid_from)
    select p_space_id, starts
    where exists (select 1 from private.contribution_plan_at(p_space_id, starts));
  else
    insert into public.contribution_plans (space_id, valid_from, mode,
      need_cents, computed_cents, currency, due_day, shares)
    values (
      p_space_id, starts,
      (p_payload ->> 'mode')::public.contribution_mode,
      (p_payload ->> 'need_cents')::bigint,
      (p_payload ->> 'computed_cents')::bigint,
      private.space_currency(p_space_id),
      (p_payload ->> 'due_day')::integer,
      (
        select coalesce(jsonb_object_agg(x.key, x.value), '{}')
        from jsonb_each(p_payload -> 'shares') x
        join public.space_members m
          on m.space_id = p_space_id and m.user_id::text = x.key
      )
    );
  end if;
  perform private.match_contributions(p_space_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- What the budgets leave out
-- ---------------------------------------------------------------------------

-- The expenses of a budget month in another currency than the main one, by
-- currency: no budget counts them, linked to a provision or not.
create function public.uncounted_spending(p_space_id uuid, p_month date)
returns table (currency text, spent_cents bigint)
language sql
stable
security invoker
set search_path = ''
as $$
  select f.currency, (-sum(f.amount_cents))::bigint
  from public.spaces s
  cross join public.budget_month_bounds(s.id, p_month) b
  join public.v_budget_flows f
    on f.space_id = s.id
    and f.booked_at between b.starts_on and b.ends_on
  where s.id = p_space_id
    and f.flow = 'expense'
    and f.currency <> s.main_currency
  group by f.currency
  having sum(f.amount_cents) <> 0
  order by f.currency;
$$;

-- ---------------------------------------------------------------------------
-- Contributions: a share is paid in its currency
-- ---------------------------------------------------------------------------

-- Every transfer of the members to the joint accounts, with the month it
-- counts in: a share is only paid in the currency its month was asked in, the
-- main one for a month without a plan. The others are not `counted`: they
-- keep the month they were booked in.
create function private.contribution_lines(p_space_id uuid)
returns table (
  transaction_id uuid,
  user_id uuid,
  amount_cents bigint,
  booked_at date,
  month date,
  exceptional boolean,
  counted boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  start_day integer;
  main text;
  own_month date;
  own_currency text;
  chosen date;
  transfer record;
  -- What each sender paid of each month: {"user_id/month": cents}.
  paid jsonb := '{}';
begin
  select s.budget_month_start_day, s.main_currency into start_day, main
  from public.spaces s where s.id = p_space_id;

  for transfer in
    select c.transaction_id, c.user_id, t.amount_cents, t.currency, t.booked_at
    from public.contributions c
    join public.transactions t on t.id = c.transaction_id
    join public.accounts a on a.id = t.account_id
    where c.space_id = p_space_id
      and c.source <> 'rejected'
      and a.owner_space_id = p_space_id
    order by t.booked_at, t.id
  loop
    own_month := public.budget_month_of(transfer.booked_at, start_day);

    select x.month into chosen
    from (
      values
        (1, (own_month - interval '1 month')::date),
        (2, own_month),
        (3, (own_month + interval '1 month')::date),
        (4, (own_month - interval '1 month')::date)
    ) as x (rank, month)
    cross join lateral private.contribution_plan_at(p_space_id, x.month) p
    cross join lateral (
      select (p.shares ->> transfer.user_id::text)::bigint as share,
        coalesce((paid ->> concat(transfer.user_id, '/', x.month))::bigint, 0)
          as paid,
        private.contribution_due_on(x.month, start_day, p.due_day) as due_on
    ) y
    where y.share > 0
      and p.currency = transfer.currency
      and not private.contribution_covers(y.paid, y.share)
      and case x.rank
        when 1 then transfer.booked_at <= y.due_on + 10
        when 3 then transfer.booked_at >= y.due_on - 10
        else true
      end
    order by x.rank
    limit 1;

    if chosen is not null then
      paid := paid || jsonb_build_object(
        concat(transfer.user_id, '/', chosen),
        coalesce((paid ->> concat(transfer.user_id, '/', chosen))::bigint, 0)
          + transfer.amount_cents
      );
    end if;

    select p.currency into own_currency
    from private.contribution_plan_at(p_space_id, own_month) p;

    transaction_id := transfer.transaction_id;
    user_id := transfer.user_id;
    amount_cents := transfer.amount_cents;
    booked_at := transfer.booked_at;
    month := coalesce(chosen, own_month);
    counted := chosen is not null
      or transfer.currency = coalesce(own_currency, main);
    exceptional := counted and chosen is null and own_currency is not null;
    return next;
  end loop;
end;
$$;

-- Same contract; only the transfers that count.
create or replace function private.contribution_ledger(p_space_id uuid)
returns table (
  transaction_id uuid,
  user_id uuid,
  amount_cents bigint,
  booked_at date,
  month date,
  exceptional boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.transaction_id, l.user_id, l.amount_cents, l.booked_at, l.month,
    l.exceptional
  from private.contribution_lines(p_space_id) l
  where l.counted;
$$;

-- Same contract; a member whose transfers of a month are all in another
-- currency has a row too, where nothing is received. The amounts of a month
-- are in the currency it was asked in.
create or replace function private.contribution_months_at(
  p_space_id uuid,
  p_today date
)
returns table (
  month date,
  user_id uuid,
  currency text,
  expected_cents bigint,
  received_cents bigint,
  extra_cents bigint,
  due_on date,
  arrived_on date,
  is_late boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day,
      public.budget_month_of(p_today, s.budget_month_start_day)
        as current_month,
      private.space_currency(s.id) as currency,
      (
        select max(
          case
            when a.connection_id is not null then a.balance_at::date
            else (
              select max(t.booked_at) from public.transactions t
              where t.account_id = a.id
            )
          end
        )
        from public.accounts a
        where a.owner_space_id = s.id and a.kind = 'checking'
      ) as known_on
    from public.spaces s
    where s.id = p_space_id
  ),
  asked as (
    select x.month, s.key::uuid as user_id, s.value::bigint as cents,
      private.contribution_due_on(x.month, sp.start_day, p.due_day) as due_on
    from space sp
    cross join lateral (
      select (sp.current_month + make_interval(months => n))::date as month
      from generate_series(-12, 1) n
    ) x
    cross join lateral private.contribution_plan_at(p_space_id, x.month) p
    cross join lateral jsonb_each_text(p.shares) s
    where s.value::bigint > 0
  ),
  lines as materialized (
    select l.*
    from private.contribution_lines(p_space_id) l
    cross join space sp
    where l.month >= sp.current_month - interval '12 months'
  ),
  transfers as (
    select l.*,
      sum(l.amount_cents) over (
        partition by l.user_id, l.month, l.exceptional
        order by l.booked_at, l.transaction_id
      ) as so_far
    from lines l
    where l.counted
  ),
  people as (
    select a.month, a.user_id from asked a
    union
    select l.month, l.user_id from lines l
  ),
  totals as (
    select p.month, p.user_id, a.cents as expected, a.due_on,
      coalesce(sum(t.amount_cents) filter (where not t.exceptional), 0)::bigint
        as received,
      coalesce(sum(t.amount_cents) filter (where t.exceptional), 0)::bigint
        as extra,
      min(t.booked_at) filter (
        where not t.exceptional
          and private.contribution_covers(t.so_far::bigint, a.cents)
      ) as arrived_on
    from people p
    left join asked a on a.month = p.month and a.user_id = p.user_id
    left join transfers t
      on t.month = p.month and t.user_id is not distinct from p.user_id
    group by p.month, p.user_id, a.cents, a.due_on
  )
  select t.month, t.user_id, coalesce(c.currency, sp.currency), t.expected,
    t.received, t.extra,
    t.due_on, t.arrived_on,
    coalesce(
      t.arrived_on is null
      and p_today > l.last_day
      and sp.known_on >= l.last_day,
      false
    )
  from totals t
  cross join space sp
  left join lateral private.contribution_plan_at(p_space_id, t.month) c on true
  cross join lateral (
    select private.working_days_after(t.due_on, 2) as last_day
  ) l
  order by t.month desc, t.user_id;
$$;

-- Same contract, whatever the currency: who sent a transfer is found even
-- when it pays no share.
create or replace function private.unknown_transfers(p_space_id uuid)
returns table (
  transaction_id uuid,
  signature text,
  label text,
  amount_cents bigint,
  booked_at date
)
language sql
stable
security definer
set search_path = ''
as $$
  select t.id, t.signature,
    concat(' ', t.normalized_label, ' ',
      public.normalize_label(t.counterparty), ' '),
    t.amount_cents, t.booked_at
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = p_space_id
    and a.kind = 'checking'
    and not a.is_card
    and t.status = 'booked'
    and t.amount_cents > 0
    and t.mirror_of is null
    and t.transfer_pair_id is null
    and t.booked_at >= current_date - interval '13 months'
    and not exists (
      select 1 from public.contributions c where c.transaction_id = t.id
    );
$$;

-- Same contract; a transfer is only guessed from what is missing in its
-- currency.
create or replace function private.contribution_guesses(p_space_id uuid)
returns table (transaction_id uuid, user_id uuid, booked_at date)
language sql
stable
security definer
set search_path = ''
as $$
  select distinct u.transaction_id, m.user_id, u.booked_at
  from private.contribution_months_at(p_space_id, current_date) x
  join public.space_members m
    on m.space_id = p_space_id and m.user_id = x.user_id
  join private.unknown_transfers(p_space_id) u
    on abs(u.booked_at - x.due_on) <= 10
    and abs(x.expected_cents - x.received_cents - u.amount_cents) < 100
  join public.transactions t
    on t.id = u.transaction_id and t.currency = x.currency
  where x.arrived_on is null;
$$;

-- Same contract; a transfer left a personal account in the currency it
-- arrived in.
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
          and t.currency = given.currency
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
          and t.currency = given.currency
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

-- Same contract, with one more status:
-- * uncounted: who sent it is known, but it is in another currency than the
--   shares and pays none.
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
  select distinct g.transaction_id, 'unknown', null::uuid, null::date, false
  from private.contribution_guesses(p_space_id) g
  where public.is_space_member(p_space_id);
$$;

-- ---------------------------------------------------------------------------
-- Transfers and provisions: only the same currency by themselves
-- ---------------------------------------------------------------------------

-- Same contract; two sides of a transfer have the same currency.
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
    select t.id, t.account_id, t.amount_cents, t.currency, t.booked_at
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
          and c.currency = t.currency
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
      and t.currency = debit.currency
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

-- Same contract; a transaction pays a provision of its currency.
create or replace function private.match_provisions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  occurrence record;
  chosen uuid;
  start_day integer;
  today_month date;
begin
  select s.budget_month_start_day into start_day
  from public.spaces s where s.id = p_space_id;
  if not found then
    return;
  end if;
  today_month := public.budget_month_of(current_date, start_day);

  for occurrence in
    select p.id as provision_id, p.amount_cents, p.currency, p.signature,
      o.due_on, o.due_month, o.cycle_start
    from public.provisions p
    cross join lateral public.provision_occurrences(p.id, current_date) o
    where p.space_id = p_space_id
      and p.signature is not null
      and o.cycle_start <= today_month
      and not exists (
        select 1 from public.provision_matches m
        where m.provision_id = p.id
          and m.due_on = o.due_on
          and m.kind <> 'rejected'
      )
    order by o.due_on, p.id
  loop
    select t.id into chosen
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    where a.owner_space_id = p_space_id
      and a.kind = 'checking'
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.amount_cents < 0
      and t.signature = occurrence.signature
      and t.currency = occurrence.currency
      and public.budget_month_of(t.booked_at, start_day)
        between occurrence.cycle_start
        and (occurrence.due_month + interval '1 month')::date
      and not exists (
        select 1 from public.provision_matches m
        where m.transaction_id = t.id
          and (m.kind <> 'rejected'
            or m.provision_id = occurrence.provision_id)
      )
    order by abs(t.booked_at - occurrence.due_on),
      abs(-t.amount_cents - occurrence.amount_cents), t.id
    limit 1;

    if found then
      insert into public.provision_matches
        (transaction_id, provision_id, due_on, kind)
      values (chosen, occurrence.provision_id, occurrence.due_on, 'auto');
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Large expenses
-- ---------------------------------------------------------------------------

-- Same contract; the limit is an amount in the main currency of the space of
-- the account, an expense in another currency is not compared with it.
create or replace function private.notify_large_expenses(p_connection_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  synced_at timestamptz;
  mark timestamptz;
begin
  select c.last_synced_at into synced_at
  from public.bank_connections c where c.id = p_connection_id;
  if synced_at is null then
    return;
  end if;
  select m.seen_until into mark
  from private.alert_marks m where m.connection_id = p_connection_id;

  -- A card purchase told before the current account showed it: its
  -- notification now speaks of the transaction the app keeps.
  update public.notifications n
  set payload = n.payload || jsonb_build_object(
    'transaction_id', kept.id, 'account_id', kept.account_id)
  from public.transactions card
  join public.transactions kept on kept.id = card.mirror_of
  where n.transaction_id = card.id
    and n.kind = 'large_expense'
    and not exists (
      select 1 from public.notifications o
      where o.transaction_id = kept.id
        and o.user_id = n.user_id
        and o.kind = n.kind
    );

  insert into public.notifications (user_id, space_id, kind, payload)
  select distinct on (t.id, m.user_id) m.user_id, m.space_id, 'large_expense',
    jsonb_build_object(
      'transaction_id', t.id,
      'account_id', t.account_id,
      'label', coalesce(nullif(btrim(t.counterparty), ''), btrim(t.raw_label)),
      'amount_cents', t.amount_cents,
      'currency', t.currency,
      'booked_on', t.booked_at
    )
  from public.accounts a
  join public.transactions t on t.account_id = a.id
  left join public.account_visibilities v on v.account_id = a.id
  join public.space_members m on m.space_id in (a.owner_space_id, v.space_id)
  join public.notification_settings s
    on s.user_id = m.user_id and -t.amount_cents >= s.large_expense_cents
  where private.fed_by(a.id, p_connection_id)
    and a.created_at <= mark
    and t.created_at > mark
    and t.booked_at >= mark::date - 10
    and t.status = 'booked'
    and t.currency = private.space_currency(a.owner_space_id)
    and exists (
      select 1 from public.v_budget_flows f
      where f.transaction_id = t.id and f.flow = 'expense'
    )
    and private.can_see_account_as(m.user_id, a.id)
  -- Through the account's own space, else the one that shows the most of it.
  order by t.id, m.user_id, m.space_id = a.owner_space_id desc,
    v.level desc, m.space_id
  on conflict do nothing;

  insert into private.alert_marks (connection_id, seen_until)
  values (p_connection_id, synced_at)
  on conflict (connection_id) do update set seen_until = excluded.seen_until;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function
  private.majority_currency(uuid),
  private.planned_currency(uuid),
  private.plan_in_main_currency(),
  private.follow_accounts_currency(),
  private.contributions_in_main_currency(uuid),
  private.contribution_lines(uuid),
  private.set_space_currency_now(uuid, text, boolean)
from public, anon, authenticated;

revoke execute on function
  public.set_space_currency(uuid, text),
  public.uncounted_spending(uuid, date)
from public, anon;

grant execute on function
  public.set_space_currency(uuid, text),
  public.uncounted_spending(uuid, date)
to authenticated;
