-- Several currencies, without conversion.
--
-- * A space has a main currency: the one its budgets, its monthly savings
--   goal, its provisions and its contributions are in. It follows the
--   currency of most of its current accounts (EUR without any) until a member
--   chooses one, or until the space plans something: what is planned never
--   changes currency by itself. In a shared space the choice is a shared
--   setting, agreed like the others. Choosing another one keeps every amount
--   and changes its currency: nothing is converted.
-- * What the month spent in another currency is no longer left out silently:
--   `uncounted_spending` gives it, by currency.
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

-- A space that has budgets keeps their currency: nothing planned changes
-- currency with this migration unless a space had planned in several.
update public.spaces s
set main_currency = planned.currency
from (
  select distinct on (b.space_id) b.space_id, b.currency
  from public.budgets b
  group by b.space_id, b.currency
  order by b.space_id, count(*) desc, b.currency
) planned
where planned.space_id = s.id and s.main_currency <> planned.currency;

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

-- Whether a space planned something in its main currency.
create function private.plans_in_main_currency(p_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
      select 1 from public.budgets b where b.space_id = p_space_id)
    or exists (
      select 1 from public.savings_goals g
      where g.space_id = p_space_id and g.account_id is null)
    or exists (
      select 1 from public.provisions p where p.space_id = p_space_id)
    or exists (
      select 1 from public.contribution_plans c
      where c.space_id = p_space_id);
$$;

-- What a space plans is in its main currency: the amounts stay, nothing is
-- converted. A project keeps the currency of the account it follows.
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
  where g.space_id = new.id and g.account_id is null
    and g.currency <> new.main_currency;
  update public.provisions p set currency = new.main_currency
  where p.space_id = new.id and p.currency <> new.main_currency;
  update public.contribution_plans c set currency = new.main_currency
  where c.space_id = new.id and c.currency <> new.main_currency;
  return null;
end;
$$;

create trigger spaces_plan_in_main_currency
after update of main_currency on public.spaces
for each row
when (old.main_currency is distinct from new.main_currency)
execute function private.plan_in_main_currency();

-- What a space planned in another currency than its budgets, while its
-- currency was guessed at each call.
update public.budgets b set currency = s.main_currency
from public.spaces s
where s.id = b.space_id and b.currency <> s.main_currency;
update public.savings_goals g set currency = s.main_currency
from public.spaces s
where s.id = g.space_id and g.account_id is null
  and g.currency <> s.main_currency;
update public.provisions p set currency = s.main_currency
from public.spaces s
where s.id = p.space_id and p.currency <> s.main_currency;
update public.contribution_plans c set currency = s.main_currency
from public.spaces s
where s.id = c.space_id and c.currency <> s.main_currency;

-- A space nobody chose a currency for follows its current accounts, as long
-- as it planned nothing: a budget never changes currency by itself.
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
    and not private.plans_in_main_currency(s.id);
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

-- Gives a space the currency a member chose, or lets it follow its current
-- accounts again.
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
  set main_currency = case when p_chosen then p_currency
      else private.majority_currency(s.id) end,
    main_currency_chosen = p_chosen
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
      p_space_id, p_currency, p_currency is not null);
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

-- Same contract, with the main currency ({currency, chosen}).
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
-- applied, whatever the currency it was proposed or replaced in.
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
begin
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
  private.plans_in_main_currency(uuid),
  private.plan_in_main_currency(),
  private.follow_accounts_currency(),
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
