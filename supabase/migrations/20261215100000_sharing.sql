-- Milestone 6: shared spaces, invitations, visibility of personal accounts,
-- agreements between members and their history.
--
-- * A shared space gathers members around common accounts, budgets and
--   provisions. Members join with an invitation link (valid 7 days) and can
--   leave at any time: their personal accounts stop being visible at once,
--   and their bank accounts in the space go back to their personal space
--   (their bank consent feeds them).
-- * Each owner chooses, account by account and space by space, what the
--   other members see of a personal account: nothing (default, no row),
--   its balance, or everything.
-- * Shared settings (combined view, shared expense mode, budgets,
--   provisions and categorization rules of a shared space) change through a
--   request every other member accepts. A member who trusts all applies
--   them without waiting. Every request stays in the space history; an
--   applied one can be undone.

-- ---------------------------------------------------------------------------
-- Types and tables
-- ---------------------------------------------------------------------------

create type public.account_visibility as enum ('balance', 'full');

create table public.account_visibilities (
  account_id uuid not null references public.accounts (id) on delete cascade,
  space_id uuid not null references public.spaces (id) on delete cascade,
  level public.account_visibility not null,
  updated_at timestamptz not null default now(),
  primary key (account_id, space_id)
);

create index account_visibilities_space_id_idx
  on public.account_visibilities (space_id);

create table public.space_invitations (
  token text primary key,
  space_id uuid not null references public.spaces (id) on delete cascade,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days'
);

create index space_invitations_space_id_idx
  on public.space_invitations (space_id);

create type public.space_request_kind as enum (
  'combined_view',
  'expense_mode',
  'budget',
  'provision',
  'rule'
);

create type public.space_request_status as enum (
  'pending',
  'applied',
  'rejected',
  'cancelled',
  'reverted'
);

create table public.space_requests (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.spaces (id) on delete cascade,
  kind public.space_request_kind not null,
  -- The state asked for; the state before once applied (null when the
  -- request created something, whose id is target_id).
  payload jsonb not null,
  previous jsonb,
  target_id uuid,
  status public.space_request_status not null default 'pending',
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references auth.users (id) on delete set null
);

create index space_requests_space_id_idx
  on public.space_requests (space_id, created_at desc);

create table public.space_request_votes (
  request_id uuid not null references public.space_requests (id)
    on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  accepted boolean not null,
  voted_at timestamptz not null default now(),
  primary key (request_id, user_id)
);

-- ---------------------------------------------------------------------------
-- Visibility
-- ---------------------------------------------------------------------------

-- The widest level at which the caller sees a personal account of another
-- member, through the shared spaces they have in common; null if none.
create function public.account_shared_level(p_account_id uuid)
returns public.account_visibility
language sql
stable
security definer
set search_path = ''
as $$
  select max(v.level)
  from public.account_visibilities v
  join public.space_members m on m.space_id = v.space_id
  where v.account_id = p_account_id
    and m.user_id = (select auth.uid());
$$;

create or replace function public.can_see_account(target_account_id uuid)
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
    where a.id = target_account_id
      and m.user_id = (select auth.uid())
  )
  or coalesce(public.account_shared_level(target_account_id) = 'full', false);
$$;

create or replace function public.can_see_transaction(
  target_transaction_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.can_see_account(
    (select t.account_id from public.transactions t
     where t.id = target_transaction_id)
  );
$$;

-- Whether the caller sees every detail of an account of p_space_id, so its
-- categories name the transactions they see.
create function public.sees_space_details(p_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.accounts a
    join public.account_visibilities v on v.account_id = a.id
    join public.space_members m on m.space_id = v.space_id
    where a.owner_space_id = p_space_id
      and v.level = 'full'
      and m.user_id = (select auth.uid())
  );
$$;

drop policy accounts_select_member on public.accounts;
create policy accounts_select_visible on public.accounts
for select to authenticated
using (
  public.is_space_member(owner_space_id)
  or public.account_shared_level(id) is not null
);

drop policy categories_select_member on public.categories;
create policy categories_select_visible on public.categories
for select to authenticated
using (
  public.is_space_member(space_id) or public.sees_space_details(space_id)
);

-- The progress of a personal project shows with the account it follows.
drop policy savings_goals_select_member on public.savings_goals;
create policy savings_goals_select_visible on public.savings_goals
for select to authenticated
using (
  public.is_space_member(space_id)
  or (
    kind = 'project'
    and account_id is not null
    and public.account_shared_level(account_id) is not null
  )
);

-- Sets what the members of p_space_id see of a personal account of the
-- caller; null hides it.
create function public.set_account_visibility(
  p_account_id uuid,
  p_space_id uuid,
  p_level public.account_visibility
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id
    where a.id = p_account_id
      and s.personal_owner_id = (select auth.uid())
  ) then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) or not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;

  if p_level is null then
    delete from public.account_visibilities
    where account_id = p_account_id and space_id = p_space_id;
  else
    insert into public.account_visibilities (account_id, space_id, level)
    values (p_account_id, p_space_id, p_level)
    on conflict (account_id, space_id)
    do update set level = excluded.level, updated_at = now();
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Moving an account between spaces
-- ---------------------------------------------------------------------------

-- Moves an account and its transactions to p_space_id: its visibility
-- settings and provision links go; a manual category stays when the target
-- space has the same default category, every other one is categorized
-- again there.
create function private.move_account(p_account_id uuid, p_space_id uuid)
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

-- Moves an account of the caller to p_space_id, their personal space or a
-- shared space they belong to: a bank account by the person who linked it,
-- a manual one by a member of its space.
create function public.move_account(p_account_id uuid, p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
begin
  select * into account from public.accounts where id = p_account_id;
  if not found
    or (account.connection_id is not null and not exists (
      select 1 from public.bank_connections c
      where c.id = account.connection_id
        and c.owner_id = (select auth.uid())
    ))
    or (account.connection_id is null
      and not public.is_space_member(account.owner_space_id))
  then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  if account.owner_space_id <> p_space_id then
    perform private.move_account(p_account_id, p_space_id);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Shared spaces and members
-- ---------------------------------------------------------------------------

create function private.check_space_name(p_name text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_name is null or length(btrim(p_name)) not between 1 and 50 then
    raise exception 'a shared space needs a name' using errcode = '22023';
  end if;
  return btrim(p_name);
end;
$$;

-- Creates a shared space whose only member, its owner, is the caller.
create function public.create_shared_space(p_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  result uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  insert into public.spaces (kind, name)
  values ('shared', private.check_space_name(p_name))
  returning id into result;
  insert into public.space_members (space_id, user_id, role)
  values (result, (select auth.uid()), 'owner');
  return result;
end;
$$;

create function public.rename_space(p_space_id uuid, p_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  update public.spaces set name = private.check_space_name(p_name)
  where id = p_space_id and kind = 'shared';
  if not found then
    raise exception 'a personal space has no name' using errcode = '22023';
  end if;
end;
$$;

-- The members of p_space_id, with their income when they show it.
create function public.space_member_profiles(p_space_id uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role public.space_role,
  trust_all boolean,
  joined_at timestamptz,
  monthly_income_cents bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id, p.display_name, p.avatar_url, m.role, m.trust_all,
    m.joined_at,
    case when p.income_visible or p.id = (select auth.uid())
      then p.monthly_income_cents end
  from public.space_members m
  join public.profiles p on p.id = m.user_id
  where m.space_id = p_space_id
    and public.is_space_member(p_space_id)
  order by m.joined_at, m.user_id;
$$;

-- Invites to a shared space of the caller: the token of a link valid for
-- seven days, usable by several people.
create function public.create_space_invitation(p_space_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  result text := replace(gen_random_uuid()::text, '-', '')
    || replace(gen_random_uuid()::text, '-', '');
begin
  if not public.is_space_member(p_space_id) or not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  insert into public.space_invitations (token, space_id, created_by)
  values (result, p_space_id, (select auth.uid()));
  return result;
end;
$$;

create function public.revoke_space_invitation(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.space_invitations i
  where i.token = p_token and public.is_space_member(i.space_id);
$$;

-- The valid invitation with p_token; raises otherwise.
create function private.valid_invitation(p_token text)
returns public.space_invitations
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result public.space_invitations;
begin
  select * into result from public.space_invitations
  where token = p_token and expires_at > now();
  if not found then
    raise exception 'invitation not found or expired' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

-- What an invitation leads to, for the person who opens it.
create function public.invitation_preview(p_token text)
returns table (
  space_id uuid,
  space_name text,
  invited_by text,
  member_count integer,
  is_member boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  invitation public.space_invitations := private.valid_invitation(p_token);
begin
  return query
  select s.id, s.name,
    (select p.display_name from public.profiles p
     where p.id = invitation.created_by),
    (select count(*)::integer from public.space_members m
     where m.space_id = s.id),
    public.is_space_member(s.id)
  from public.spaces s
  where s.id = invitation.space_id;
end;
$$;

-- Joins the space of an invitation; the combined view needs everyone's
-- agreement again.
create function public.accept_space_invitation(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  invitation public.space_invitations := private.valid_invitation(p_token);
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if not public.is_space_member(invitation.space_id) then
    insert into public.space_members (space_id, user_id, role)
    values (invitation.space_id, (select auth.uid()), 'member');
    update public.spaces set combined_view = false
    where id = invitation.space_id;
  end if;
  return invitation.space_id;
end;
$$;

-- Leaves a shared space: the caller's personal accounts stop being visible
-- there, their bank accounts in the space go back to their personal space,
-- the oldest member left becomes the owner, and requests waiting only for
-- the caller are settled. The last member out deletes the space.
create function public.leave_space(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  personal uuid;
  account record;
  request record;
begin
  if not public.is_space_member(p_space_id) or not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  select s.id into personal from public.spaces s
  where s.personal_owner_id = me;

  delete from public.account_visibilities v
  using public.accounts a
  where a.id = v.account_id
    and a.owner_space_id = personal
    and v.space_id = p_space_id;

  for account in
    select a.id from public.accounts a
    join public.bank_connections c on c.id = a.connection_id
    where a.owner_space_id = p_space_id and c.owner_id = me
  loop
    perform private.move_account(account.id, personal);
  end loop;

  delete from public.space_request_votes v
  using public.space_requests r
  where r.id = v.request_id and r.space_id = p_space_id
    and r.status = 'pending' and v.user_id = me;
  delete from public.space_members
  where space_id = p_space_id and user_id = me;

  if not exists (
    select 1 from public.space_members where space_id = p_space_id
  ) then
    delete from public.spaces where id = p_space_id;
    return;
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

  for request in
    select r.id from public.space_requests r
    where r.space_id = p_space_id and r.status = 'pending'
    order by r.created_at
  loop
    perform private.settle_request(request.id);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Agreements
-- ---------------------------------------------------------------------------

-- The functions that change a shared setting move to private; their public
-- names become the gate below, with the same signatures.
alter function public.set_budget(uuid, uuid, bigint, boolean)
  set schema private;
alter function private.set_budget(uuid, uuid, bigint, boolean)
  rename to set_budget_now;
alter function public.delete_budget(uuid) set schema private;
alter function private.delete_budget(uuid) rename to delete_budget_now;
alter function public.create_provision(
  uuid, text, bigint, uuid, date[], uuid) set schema private;
alter function private.create_provision(
  uuid, text, bigint, uuid, date[], uuid) rename to create_provision_now;
alter function public.update_provision(
  uuid, text, bigint, uuid, date[], uuid) set schema private;
alter function private.update_provision(
  uuid, text, bigint, uuid, date[], uuid) rename to update_provision_now;
alter function public.delete_provision(uuid) set schema private;
alter function private.delete_provision(uuid) rename to delete_provision_now;
alter function public.create_categorization_rule(uuid, text, uuid)
  set schema private;
alter function private.create_categorization_rule(uuid, text, uuid)
  rename to create_categorization_rule_now;
alter function public.delete_categorization_rule(uuid) set schema private;
alter function private.delete_categorization_rule(uuid)
  rename to delete_categorization_rule_now;

revoke execute on function
  private.set_budget_now(uuid, uuid, bigint, boolean),
  private.delete_budget_now(uuid),
  private.create_provision_now(uuid, text, bigint, uuid, date[], uuid),
  private.update_provision_now(uuid, text, bigint, uuid, date[], uuid),
  private.delete_provision_now(uuid),
  private.create_categorization_rule_now(uuid, text, uuid),
  private.delete_categorization_rule_now(uuid)
from public, anon, authenticated;

-- The current state of what p_payload changes, in the same shape; null
-- when the request creates something.
create function private.request_previous(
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

-- Applies p_payload of a request of p_kind; the id of what it created, if
-- anything.
create function private.apply_payload(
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

-- Applies a pending request once every other member accepted it or
-- trusts all.
create function private.settle_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request public.space_requests;
  before_state jsonb;
  created uuid;
begin
  select * into request from public.space_requests
  where id = p_request_id and status = 'pending'
  for update;
  if not found or exists (
    select 1 from public.space_members m
    where m.space_id = request.space_id
      and m.user_id is distinct from request.created_by
      and not m.trust_all
      and not exists (
        select 1 from public.space_request_votes v
        where v.request_id = request.id
          and v.user_id = m.user_id
          and v.accepted
      )
  ) then
    return;
  end if;

  before_state := private.request_previous(
    request.space_id, request.kind, request.payload);
  created := private.apply_payload(
    request.space_id, request.kind, request.payload);
  update public.space_requests
  set status = 'applied', previous = before_state,
    target_id = coalesce(created, (request.payload ->> 'provision_id')::uuid,
      (request.payload ->> 'rule_id')::uuid),
    decided_at = now(), decided_by = (select auth.uid())
  where id = request.id;
end;
$$;

-- Records a request of the caller in a shared space and applies it when
-- nobody has to agree; returns whether it was applied, and its id.
create function private.request_change(
  p_space_id uuid,
  p_kind public.space_request_kind,
  p_payload jsonb,
  out applied boolean,
  out request_id uuid,
  out created_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  insert into public.space_requests (space_id, kind, payload, created_by)
  values (p_space_id, p_kind, p_payload, (select auth.uid()))
  returning id into request_id;
  insert into public.space_request_votes (request_id, user_id, accepted)
  values (request_id, (select auth.uid()), true);
  perform private.settle_request(request_id);
  select r.status = 'applied', r.target_id into applied, created_id
  from public.space_requests r where r.id = request_id;
end;
$$;

-- Whether p_space_id is shared, so a change needs the members' agreement.
create function private.is_shared(p_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  );
$$;

-- The gates. In a personal space they change at once; in a shared space
-- they return null until the change is applied.

create function public.set_budget(
  p_space_id uuid,
  p_category_id uuid,
  p_amount_cents bigint,
  p_rollover boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  change record;
begin
  if not private.is_shared(p_space_id) then
    return private.set_budget_now(
      p_space_id, p_category_id, p_amount_cents, p_rollover);
  end if;
  select * into change from private.request_change(p_space_id, 'budget', jsonb_build_object(
    'currency', private.space_currency(p_space_id),
    'category_id', p_category_id,
    'amount_cents', p_amount_cents,
    'rollover', p_rollover
  ));
  if not change.applied then
    return null;
  end if;
  return (select b.id from public.budgets b
          where b.space_id = p_space_id
            and b.category_id is not distinct from p_category_id);
end;
$$;

create function public.delete_budget(p_budget_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  budget public.budgets;
begin
  select * into budget from public.budgets where id = p_budget_id;
  if not found or not private.is_shared(budget.space_id) then
    perform private.delete_budget_now(p_budget_id);
    return;
  end if;
  perform private.request_change(budget.space_id, 'budget',
    jsonb_build_object('category_id', budget.category_id, 'deleted', true,
      'currency', budget.currency));
end;
$$;

create function public.create_provision(
  p_space_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_source_transaction_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  change record;
begin
  if not private.is_shared(p_space_id) then
    return private.create_provision_now(p_space_id, p_name, p_amount_cents,
      p_category_id, p_due_dates, p_source_transaction_id);
  end if;
  select * into change from private.request_change(p_space_id, 'provision',
    jsonb_build_object(
      'currency', private.space_currency(p_space_id),
      'name', p_name,
      'amount_cents', p_amount_cents,
      'category_id', p_category_id,
      'due_dates', to_jsonb(p_due_dates),
      'source_transaction_id', p_source_transaction_id
    ));
  return change.created_id;
end;
$$;

create function public.update_provision(
  p_provision_id uuid,
  p_name text,
  p_amount_cents bigint,
  p_category_id uuid,
  p_due_dates date[],
  p_source_transaction_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  space uuid := (select p.space_id from public.provisions p
                 where p.id = p_provision_id);
begin
  if space is null or not private.is_shared(space) then
    perform private.update_provision_now(p_provision_id, p_name,
      p_amount_cents, p_category_id, p_due_dates, p_source_transaction_id);
    return;
  end if;
  perform private.request_change(space, 'provision', jsonb_build_object(
    'currency', private.space_currency(space),
    'provision_id', p_provision_id,
    'name', p_name,
    'amount_cents', p_amount_cents,
    'category_id', p_category_id,
    'due_dates', to_jsonb(p_due_dates),
    'source_transaction_id', p_source_transaction_id
  ));
end;
$$;

create function public.delete_provision(p_provision_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  space uuid := (select p.space_id from public.provisions p
                 where p.id = p_provision_id);
begin
  if space is null or not private.is_shared(space) then
    perform private.delete_provision_now(p_provision_id);
    return;
  end if;
  perform private.request_change(space, 'provision', jsonb_build_object(
    'provision_id', p_provision_id, 'deleted', true,
    'name', (select p.name from public.provisions p
             where p.id = p_provision_id)));
end;
$$;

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
  change record;
begin
  if not private.is_shared(p_space_id) then
    return private.create_categorization_rule_now(
      p_space_id, p_fragment, p_category_id);
  end if;
  select * into change from private.request_change(p_space_id, 'rule', jsonb_build_object(
    'pattern', p_fragment, 'category_id', p_category_id));
  return change.created_id;
end;
$$;

create function public.delete_categorization_rule(p_rule_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  space uuid := (select r.space_id from public.categorization_rules r
                 where r.id = p_rule_id);
begin
  if space is null or not private.is_shared(space) then
    perform private.delete_categorization_rule_now(p_rule_id);
    return;
  end if;
  perform private.request_change(space, 'rule', jsonb_build_object(
    'rule_id', p_rule_id, 'deleted', true,
    'pattern', (select r.pattern from public.categorization_rules r
                where r.id = p_rule_id)));
end;
$$;

-- Asks for the combined view of a shared space, or withdraws it: a
-- withdrawal applies at once, for everyone.
create function public.set_combined_view(p_space_id uuid, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_shared(p_space_id) then
    raise exception 'a personal space has no combined view'
      using errcode = '22023';
  end if;
  if p_enabled then
    perform private.request_change(p_space_id, 'combined_view',
      jsonb_build_object('enabled', true));
    return;
  end if;
  if not public.is_space_member(p_space_id) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  update public.spaces set combined_view = false where id = p_space_id;
  update public.space_requests set status = 'cancelled', decided_at = now(),
    decided_by = (select auth.uid())
  where space_id = p_space_id and kind = 'combined_view'
    and status = 'pending';
end;
$$;

create function public.set_shared_expense_mode(
  p_space_id uuid,
  p_mode public.shared_expense_mode
)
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
  perform private.request_change(p_space_id, 'expense_mode',
    jsonb_build_object('mode', p_mode));
end;
$$;

-- Accepts or refuses a pending request of another member: one refusal
-- rejects it.
create function public.respond_to_request(
  p_request_id uuid,
  p_accept boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request public.space_requests;
begin
  select * into request from public.space_requests
  where id = p_request_id and status = 'pending';
  if not found or not public.is_space_member(request.space_id) then
    raise exception 'request not found' using errcode = '42501';
  end if;
  insert into public.space_request_votes (request_id, user_id, accepted)
  values (p_request_id, (select auth.uid()), p_accept)
  on conflict (request_id, user_id)
  do update set accepted = excluded.accepted, voted_at = now();
  if not p_accept then
    update public.space_requests
    set status = 'rejected', decided_at = now(),
      decided_by = (select auth.uid())
    where id = p_request_id;
    return;
  end if;
  perform private.settle_request(p_request_id);
end;
$$;

-- Withdraws a pending request of the caller.
create function public.cancel_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.space_requests
  set status = 'cancelled', decided_at = now(),
    decided_by = (select auth.uid())
  where id = p_request_id and status = 'pending'
    and created_by = (select auth.uid());
  if not found then
    raise exception 'request not found' using errcode = '42501';
  end if;
end;
$$;

-- Undoes an applied change: what it replaced comes back at once. A
-- combined view is asked for again instead.
create function public.revert_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request public.space_requests;
  inverse jsonb;
begin
  select * into request from public.space_requests
  where id = p_request_id and status = 'applied' and kind <> 'combined_view'
  for update;
  if not found or not public.is_space_member(request.space_id) then
    raise exception 'request not found' using errcode = '42501';
  end if;
  inverse := coalesce(request.previous, case request.kind
    when 'provision' then
      jsonb_build_object('provision_id', request.target_id, 'deleted', true)
    when 'rule' then
      jsonb_build_object('rule_id', request.target_id, 'deleted', true)
  end);
  perform private.apply_payload(request.space_id, request.kind, inverse);
  update public.space_requests
  set status = 'reverted', decided_at = now(),
    decided_by = (select auth.uid())
  where id = p_request_id;
end;
$$;

-- Trusts all the changes the other members of a shared space propose, or
-- stops; trusting settles the requests that only waited for the caller.
create function public.set_trust_all(p_space_id uuid, p_trust boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request record;
begin
  if not private.is_shared(p_space_id)
    or not public.is_space_member(p_space_id)
  then
    raise exception 'space not found' using errcode = '42501';
  end if;
  update public.space_members set trust_all = p_trust
  where space_id = p_space_id and user_id = (select auth.uid());
  if p_trust then
    for request in
      select r.id from public.space_requests r
      where r.space_id = p_space_id and r.status = 'pending'
      order by r.created_at
    loop
      perform private.settle_request(request.id);
    end loop;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Combined view in the balance header
-- ---------------------------------------------------------------------------

-- Same as before; with the combined view, the current accounts the members
-- made visible in the space add to its balance.
create or replace function public.balance_header(p_space_id uuid)
returns table (
  currency text,
  balance_cents bigint,
  reserved_cents bigint,
  planned_out_cents bigint,
  planned_in_cents bigint,
  available_cents bigint,
  month_end_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with space as (
    select public.budget_month_of(current_date, s.budget_month_start_day)
      as month, s.combined_view
    from public.spaces s
    where s.id = p_space_id
  ),
  balances as (
    select a.currency,
      sum(coalesce(a.expected_balance_cents, a.balance_cents))::bigint as cents
    from public.accounts a
    where a.kind = 'checking'
      and (
        a.owner_space_id = p_space_id
        or (
          (select sp.combined_view from space sp)
          and exists (
            select 1 from public.account_visibilities v
            where v.account_id = a.id and v.space_id = p_space_id
          )
        )
      )
    group by a.currency
  ),
  reserved as (
    select p.currency, sum(p.reserved_cents)::bigint as cents
    from space sp
    cross join lateral public.provision_progress(p_space_id, sp.month) p
    group by p.currency
  ),
  planned as (
    select r.currency,
      coalesce(-sum(r.amount_cents) filter (where r.amount_cents < 0), 0)::bigint
        as out_cents,
      coalesce(sum(r.amount_cents) filter (where r.amount_cents > 0), 0)::bigint
        as in_cents
    from public.recurring_series(p_space_id) r
    where r.expected
    group by r.currency
  ),
  currencies as (
    select b.currency from balances b
    union select r.currency from reserved r
    union select p.currency from planned p
  ),
  totals as (
    select c.currency,
      coalesce(b.cents, 0) as balance,
      coalesce(r.cents, 0) as reserved,
      coalesce(p.out_cents, 0) as planned_out,
      coalesce(p.in_cents, 0) as planned_in
    from currencies c
    left join balances b on b.currency = c.currency
    left join reserved r on r.currency = c.currency
    left join planned p on p.currency = c.currency
    where exists (select 1 from space)
  )
  select t.currency, t.balance, t.reserved, t.planned_out, t.planned_in,
    t.balance - t.reserved - t.planned_out,
    t.balance - t.planned_out + t.planned_in
  from totals t
  order by t.currency;
$$;

-- ---------------------------------------------------------------------------
-- Net worth by space
-- ---------------------------------------------------------------------------

-- The accounts each space of the caller shows (its own, and the personal
-- accounts its members made visible there), by kind and currency: the
-- "Total" of a space is what it shows, the same for every member.
drop view public.v_net_worth;
create view public.v_net_worth
with (security_invoker = true)
as
with shown as (
  select a.owner_space_id as space_id, a.kind, a.currency, a.balance_cents,
    a.expected_balance_cents, a.is_card
  from public.accounts a
  where public.is_space_member(a.owner_space_id)
  union all
  select v.space_id, a.kind, a.currency, a.balance_cents,
    a.expected_balance_cents, a.is_card
  from public.accounts a
  join public.account_visibilities v on v.account_id = a.id
  where public.is_space_member(v.space_id)
)
select
  s.space_id,
  s.kind,
  s.currency,
  sum(s.balance_cents)::bigint as balance_cents,
  count(*)::integer as account_count,
  case
    when bool_or(s.expected_balance_cents is not null)
      then sum(coalesce(s.expected_balance_cents, s.balance_cents))::bigint
  end as expected_balance_cents
from shown s
where not s.is_card and s.currency is not null
group by s.space_id, s.kind, s.currency;

revoke all on public.v_net_worth from anon, authenticated;
grant select on public.v_net_worth to authenticated;

-- ---------------------------------------------------------------------------
-- Privileges and RLS
-- ---------------------------------------------------------------------------

alter table public.account_visibilities enable row level security;
alter table public.space_invitations enable row level security;
alter table public.space_requests enable row level security;
alter table public.space_request_votes enable row level security;

create policy account_visibilities_select_member
on public.account_visibilities
for select to authenticated
using (public.is_space_member(space_id));

create policy space_invitations_select_member on public.space_invitations
for select to authenticated
using (public.is_space_member(space_id));

create policy space_requests_select_member on public.space_requests
for select to authenticated
using (public.is_space_member(space_id));

create policy space_request_votes_select_member
on public.space_request_votes
for select to authenticated
using (
  exists (
    select 1 from public.space_requests r
    where r.id = request_id and public.is_space_member(r.space_id)
  )
);

revoke all on public.account_visibilities, public.space_invitations,
  public.space_requests, public.space_request_votes
from anon, authenticated;

grant select on public.account_visibilities, public.space_invitations,
  public.space_requests, public.space_request_votes
to authenticated;

revoke execute on function
  private.move_account(uuid, uuid),
  private.check_space_name(text),
  private.valid_invitation(text),
  private.request_previous(uuid, public.space_request_kind, jsonb),
  private.apply_payload(uuid, public.space_request_kind, jsonb),
  private.settle_request(uuid),
  private.request_change(uuid, public.space_request_kind, jsonb),
  private.is_shared(uuid)
from public, anon, authenticated;

revoke execute on function
  public.account_shared_level(uuid),
  public.sees_space_details(uuid),
  public.set_account_visibility(uuid, uuid, public.account_visibility),
  public.move_account(uuid, uuid),
  public.create_shared_space(text),
  public.rename_space(uuid, text),
  public.space_member_profiles(uuid),
  public.create_space_invitation(uuid),
  public.revoke_space_invitation(text),
  public.invitation_preview(text),
  public.accept_space_invitation(text),
  public.leave_space(uuid),
  public.set_budget(uuid, uuid, bigint, boolean),
  public.delete_budget(uuid),
  public.create_provision(uuid, text, bigint, uuid, date[], uuid),
  public.update_provision(uuid, text, bigint, uuid, date[], uuid),
  public.delete_provision(uuid),
  public.create_categorization_rule(uuid, text, uuid),
  public.delete_categorization_rule(uuid),
  public.set_combined_view(uuid, boolean),
  public.set_shared_expense_mode(uuid, public.shared_expense_mode),
  public.respond_to_request(uuid, boolean),
  public.cancel_request(uuid),
  public.revert_request(uuid),
  public.set_trust_all(uuid, boolean)
from public, anon;

grant execute on function
  public.account_shared_level(uuid),
  public.sees_space_details(uuid),
  public.set_account_visibility(uuid, uuid, public.account_visibility),
  public.move_account(uuid, uuid),
  public.create_shared_space(text),
  public.rename_space(uuid, text),
  public.space_member_profiles(uuid),
  public.create_space_invitation(uuid),
  public.revoke_space_invitation(text),
  public.invitation_preview(text),
  public.accept_space_invitation(text),
  public.leave_space(uuid),
  public.set_budget(uuid, uuid, bigint, boolean),
  public.delete_budget(uuid),
  public.create_provision(uuid, text, bigint, uuid, date[], uuid),
  public.update_provision(uuid, text, bigint, uuid, date[], uuid),
  public.delete_provision(uuid),
  public.create_categorization_rule(uuid, text, uuid),
  public.delete_categorization_rule(uuid),
  public.set_combined_view(uuid, boolean),
  public.set_shared_expense_mode(uuid, public.shared_expense_mode),
  public.respond_to_request(uuid, boolean),
  public.cancel_request(uuid),
  public.revert_request(uuid),
  public.set_trust_all(uuid, boolean)
to authenticated;

-- ---------------------------------------------------------------------------
-- Realtime: members see each other's changes without refreshing
-- ---------------------------------------------------------------------------

alter publication supabase_realtime add table
  public.spaces,
  public.space_members,
  public.account_visibilities,
  public.space_requests,
  public.space_request_votes;
