-- The rules between the members of a shared space, tightened.
--
-- * Undoing an applied change is for a member the change did without (they
--   trust all, see `settle_request`), and only while nothing replaced it
--   since; the other members are told.
-- * Leaving a space ends its invitations, and an invitation is worth what
--   its author is: it stops when they are no longer a member.
-- * `transactions.transfer_pair_id` and `transactions.mirror_of` are no
--   longer readable: they pointed at accounts their reader may not see. The
--   views give the pair only to who can read it (the others get the
--   transaction's own id, while its category tells a transfer anyway), and a
--   card line that repeats another one shows to the members of its account's
--   space only.
-- * An account shown in full gives the categories its visible transactions
--   use, not every category of its owner.

-- ---------------------------------------------------------------------------
-- Undoing a change
-- ---------------------------------------------------------------------------

-- The order in which the changes of a space applied; `decided_at` is the
-- time of a transaction, which several changes may share.
create sequence private.space_request_applied_seq;

alter table public.space_requests add column applied_order bigint;

update public.space_requests r
set applied_order = o.applied_order
from (
  select x.id,
    nextval('private.space_request_applied_seq') as applied_order
  from (
    select id from public.space_requests
    where status in ('applied', 'reverted')
    order by decided_at, created_at, id
  ) x
) o
where o.id = r.id;

create function private.number_applied_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'applied'
    and (tg_op = 'INSERT' or old.status is distinct from 'applied')
  then
    new.applied_order := nextval('private.space_request_applied_seq');
  end if;
  return new;
end;
$$;

revoke execute on function private.number_applied_request()
from public, anon, authenticated;

create trigger space_requests_number_applied
before insert or update of status on public.space_requests
for each row execute function private.number_applied_request();

-- Undoes an applied change: what it replaced comes back at once. Only a
-- member the change did without may: neither its author nor who accepted
-- it, who agree on another state by a new request. A change that another
-- one replaced since is refused: its previous state is no longer the one
-- before the current state. A combined view is asked for again instead.
create or replace function public.revert_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  request public.space_requests;
  inverse jsonb;
begin
  select * into request from public.space_requests
  where id = p_request_id and status = 'applied' and kind <> 'combined_view'
  for update;
  if not found
    or not public.is_space_member(request.space_id)
    or request.created_by is not distinct from me
    or exists (
      select 1 from public.space_request_votes v
      where v.request_id = request.id and v.user_id = me and v.accepted
    )
  then
    raise exception 'request not found' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.space_requests later
    where later.space_id = request.space_id
      and later.kind = request.kind
      and later.status = 'applied'
      and later.id <> request.id
      and later.applied_order > request.applied_order
      and case request.kind
        when 'budget' then
          (later.payload ->> 'category_id')
            is not distinct from (request.payload ->> 'category_id')
        when 'provision' then
          later.target_id is not distinct from request.target_id
        when 'rule' then
          later.target_id is not distinct from request.target_id
        else true
      end
  ) then
    raise exception 'another change replaced this one'
      using errcode = '55000';
  end if;
  inverse := coalesce(request.previous, case request.kind
    when 'provision' then
      jsonb_build_object('provision_id', request.target_id, 'deleted', true)
    when 'rule' then
      jsonb_build_object('rule_id', request.target_id, 'deleted', true)
  end);
  perform private.apply_payload(request.space_id, request.kind, inverse);
  update public.space_requests
  set status = 'reverted', decided_at = now(), decided_by = me
  where id = p_request_id;
end;
$$;

-- Same contract; an undone change is told to the other members, as a
-- change of who undid it (not again to who already read of the change).
create or replace function private.on_request_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_request_notifications(new.space_id);
  if new.status = 'applied' then
    insert into public.notifications (user_id, space_id, kind, payload)
    select m.user_id, new.space_id, 'change_applied',
      private.request_payload(new)
    from public.space_members m
    join public.notification_settings s
      on s.user_id = m.user_id and s.applied_changes
    where m.space_id = new.space_id
      and m.user_id is distinct from new.created_by
      and m.user_id is distinct from new.decided_by
      and not exists (
        select 1 from public.space_request_votes v
        where v.request_id = new.id and v.user_id = m.user_id
      )
    on conflict do nothing;
  elsif new.status = 'reverted' then
    delete from public.notifications
    where request_id = new.id and read_at is null;
    insert into public.notifications (user_id, space_id, kind, payload)
    select m.user_id, new.space_id, 'change_applied',
      private.request_payload(new) || jsonb_build_object(
        'reverted', true,
        'author_name', (
          select nullif(btrim(p.display_name), '') from public.profiles p
          where p.id = new.decided_by
        )
      )
    from public.space_members m
    join public.notification_settings s
      on s.user_id = m.user_id and s.applied_changes
    where m.space_id = new.space_id
      and m.user_id is distinct from new.decided_by
    on conflict do nothing;
  end if;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Invitations
-- ---------------------------------------------------------------------------

-- The valid invitation with p_token; raises otherwise. An invitation whose
-- author is no longer a member of the space is not valid.
create or replace function private.valid_invitation(p_token text)
returns public.space_invitations
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.space_invitations;
begin
  select i.* into result from public.space_invitations i
  where i.token = p_token
    and i.expires_at > now()
    and exists (
      select 1 from public.space_members m
      where m.space_id = i.space_id and m.user_id = i.created_by
    );
  if not found then
    raise exception 'invitation not found or expired' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

-- Same contract; the invitations of the space end with the membership, all
-- of them: who leaves could read every one.
create or replace function private.leave_space_as(
  p_user_id uuid,
  p_space_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := private.act_as(p_user_id);
  personal uuid;
  request record;
  source record;
begin
  -- What only waited for them applies while they may still change the space.
  -- A change that can no longer apply is cancelled: it must keep nobody in.
  update public.space_members set trust_all = true
  where space_id = p_space_id and user_id = p_user_id;
  for request in
    select r.id from public.space_requests r
    where r.space_id = p_space_id and r.status = 'pending'
    order by r.created_at
  loop
    begin
      perform private.settle_request(request.id);
    exception when others then
      update public.space_requests
      set status = 'cancelled', decided_at = now(), decided_by = p_user_id
      where id = request.id;
    end;
  end loop;

  select s.id into personal from public.spaces s
  where s.personal_owner_id = p_user_id;
  delete from public.account_visibilities v
  using public.accounts a
  where a.id = v.account_id
    and a.owner_space_id = personal
    and v.space_id = p_space_id;

  -- Their bank stops feeding the common accounts, which stay in the space
  -- while another member feeds them.
  for source in
    select a.id as account_id, a.connection_id
    from public.accounts a
    join public.bank_connections c on c.id = a.connection_id
    where a.owner_space_id = p_space_id and c.owner_id = p_user_id
    union all
    select s.account_id, s.connection_id
    from public.account_sources s
    join public.accounts a on a.id = s.account_id
    where a.owner_space_id = p_space_id and s.owner_id = p_user_id
  loop
    perform private.detach_source(source.account_id, source.connection_id,
      true);
  end loop;

  delete from public.space_request_votes v
  using public.space_requests r
  where r.id = v.request_id and r.space_id = p_space_id
    and r.status = 'pending' and v.user_id = p_user_id;
  delete from public.space_invitations where space_id = p_space_id;
  delete from public.space_members
  where space_id = p_space_id and user_id = p_user_id;

  if not exists (
    select 1 from public.space_members where space_id = p_space_id
  ) then
    perform private.take_back_expense(e.transaction_id)
    from public.shared_expenses e where e.space_id = p_space_id;
    delete from public.spaces where id = p_space_id;
  end if;

  update public.space_members set role = 'owner'
  where space_id = p_space_id
    and user_id = (
      select m.user_id from public.space_members m
      where m.space_id = p_space_id
      order by m.joined_at, m.user_id
      limit 1
    )
    and not exists (
      select 1 from public.space_members o
      where o.space_id = p_space_id and o.role = 'owner'
    );

  perform set_config('request.jwt.claims', claims, true);
end;
$$;

-- ---------------------------------------------------------------------------
-- What links two transactions
-- ---------------------------------------------------------------------------

-- Whether the caller is a member of the space of an account.
create function public.is_account_member(p_account_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.accounts a
    join public.space_members m on m.space_id = a.owner_space_id
    where a.id = p_account_id
      and m.user_id = (select auth.uid())
  );
$$;

-- Same contract; a card line that repeats a line of a current account shows
-- to the members of its account's space only: the others may not see that
-- current account, and no view counts the line.
create or replace function public.can_see_transaction(
  target_transaction_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select public.is_account_member(t.account_id)
      or (t.mirror_of is null and public.can_see_account(t.account_id))
    from public.transactions t
    where t.id = target_transaction_id
  ), false);
$$;

drop policy transactions_select_visible on public.transactions;
create policy transactions_select_visible on public.transactions
for select to authenticated
using (
  (
    public.can_see_account(account_id)
    and (mirror_of is null or public.is_account_member(account_id))
  )
  or public.sees_shared_expense(id)
);

-- Whether a card line repeats a line of a current account: the views leave
-- it out.
create function public.is_card_mirror(p_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select t.mirror_of is not null
    from public.transactions t
    where t.id = p_transaction_id
  ), false);
$$;

-- The other leg of an internal transfer, for who can read it: for the
-- others the transaction is paired with nothing. The server, which has no
-- caller, reads every pair.
create function public.visible_transfer_pair(p_transaction_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when t.transfer_pair_id is null then null
    when (select auth.uid()) is null
      or public.can_see_transaction(t.transfer_pair_id)
      or public.sees_shared_expense(t.transfer_pair_id)
      then t.transfer_pair_id
  end
  from public.transactions t
  where t.id = p_transaction_id;
$$;

-- Whether the caller, who reads a transaction and not its other leg, still
-- reads that it is a transfer: its parts say so, by their category. The list
-- then keeps counting it as a transfer, not as an expense or an income.
create function public.shown_as_transfer(p_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.transactions t
    join public.transaction_splits s on s.transaction_id = t.id
    join public.categories c on c.id = s.category_id
    where t.id = p_transaction_id
      and t.transfer_pair_id is not null
      and c.system_kind = 'transfer'
      and public.can_see_transaction(t.id)
  );
$$;

revoke execute on function
  public.is_account_member(uuid),
  public.is_card_mirror(uuid),
  public.visible_transfer_pair(uuid),
  public.shown_as_transfer(uuid)
from public, anon;

grant execute on function
  public.is_account_member(uuid),
  public.is_card_mirror(uuid),
  public.visible_transfer_pair(uuid),
  public.shown_as_transfer(uuid)
to authenticated, service_role;

-- Every column but `mirror_of` and `transfer_pair_id`. A column added later
-- is granted here, or stays out of reach of the app.
revoke select on public.transactions from authenticated;
grant select (
  id, account_id, provider_tx_id, fingerprint, booked_at, value_at,
  amount_cents, currency, raw_label, counterparty, status, created_at,
  merchant_category_code, bank_transaction_code, proprietary_code,
  normalized_label, signature, version, remittance_lines, import_id
) on public.transactions to authenticated;

-- Same columns. Who cannot read the other leg of a transfer gets the
-- transaction's own id as its pair when its category already tells a
-- transfer: the app only asks whether there is a pair, and the id points at
-- nothing hidden. Otherwise the pair is null.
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
  coalesce(
    public.visible_transfer_pair(t.id),
    case when public.shown_as_transfer(t.id) then t.id end
  ) as transfer_pair_id,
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
where not public.is_card_mirror(t.id)
  and (a.id is not null or e.transaction_id is not null);

-- Same contract.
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
left join public.transactions p
  on c.system_kind = 'transfer'
  and p.id = public.visible_transfer_pair(t.id)
left join public.accounts pa on pa.id = p.account_id
left join public.provision_matches pm
  on pm.transaction_id = t.id and pm.kind <> 'rejected'
where not public.is_card_mirror(t.id)
  and (
    a.kind = 'checking'
    or exists (
      select 1 from public.shared_expenses e
      where e.transaction_id = t.id and e.space_id = s.space_id
    )
  );

-- Same contract.
create or replace function public.recurring_series(p_space_id uuid)
returns table (
  signature text,
  account_id uuid,
  currency text,
  amount_cents bigint,
  last_booked_on date,
  next_due_on date,
  expected boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select s.budget_month_start_day as start_day,
      public.budget_month_of(current_date, s.budget_month_start_day)
        as current_month
    from public.spaces s
    where s.id = p_space_id
  ),
  recent as (
    select t.id, t.signature, t.account_id, t.currency, t.amount_cents,
      t.booked_at, sign(t.amount_cents) as direction,
      public.budget_month_of(t.booked_at, sp.start_day) as month,
      sp.current_month
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    cross join space sp
    where a.owner_space_id = p_space_id
      and a.kind = 'checking'
      and t.signature is not null
      and t.amount_cents <> 0
      and t.booked_at >= public.budget_month_start(
        (sp.current_month - interval '3 months')::date, sp.start_day)
      and not public.is_card_mirror(t.id)
      and public.visible_transfer_pair(t.id) is null
      and not exists (
        select 1 from public.provision_matches m
        where m.transaction_id = t.id and m.kind <> 'rejected'
      )
  ),
  series as (
    select r.signature, r.direction, r.currency
    from recent r
    where r.month < r.current_month
    group by r.signature, r.direction, r.currency
    having count(*) = 3 and count(distinct r.month) = 3
  ),
  latest as (
    select distinct on (r.signature, r.direction, r.currency) r.*
    from recent r
    join series s
      on s.signature = r.signature
      and s.direction = r.direction
      and s.currency = r.currency
    where r.month < r.current_month
    order by r.signature, r.direction, r.currency, r.booked_at desc, r.id desc
  )
  select l.signature, l.account_id, l.currency, l.amount_cents, l.booked_at,
    (l.booked_at + interval '1 month')::date,
    not exists (
      select 1 from recent r
      where r.signature = l.signature
        and r.direction = l.direction
        and r.currency = l.currency
        and r.month = l.current_month
    )
    and (l.booked_at + interval '1 month')::date
      < public.budget_month_start(
        (l.current_month + interval '1 month')::date, sp.start_day)
  from latest l
  cross join space sp
  order by abs(l.amount_cents) desc, l.signature;
$$;

-- ---------------------------------------------------------------------------
-- The categories of an account shown in full
-- ---------------------------------------------------------------------------

-- Whether a category, or one of its subcategories, names a part of a
-- transaction another member shows the caller.
create function public.names_shown_transaction(p_category_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.categories c
    join public.transaction_splits s on s.category_id = c.id
    join public.transactions t on t.id = s.transaction_id
    join public.account_visibilities v on v.account_id = t.account_id
    join public.space_members m on m.space_id = v.space_id
    where (c.id = p_category_id or c.parent_id = p_category_id)
      and t.mirror_of is null
      and v.level = 'full'
      and m.user_id = (select auth.uid())
  );
$$;

revoke execute on function public.names_shown_transaction(uuid)
from public, anon;
grant execute on function public.names_shown_transaction(uuid)
to authenticated;

drop policy categories_select_visible on public.categories;
create policy categories_select_visible on public.categories
for select to authenticated
using (
  public.is_space_member(space_id)
  or (
    public.sees_space_details(space_id)
    and public.names_shown_transaction(id)
  )
);
