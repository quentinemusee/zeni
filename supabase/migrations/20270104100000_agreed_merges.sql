-- Zeni: two common accounts become one with the agreement of the members.
--
-- `merge_common_account` joined them on the word of the member whose bank
-- feeds the first one, though the lines and the balance of the other
-- member's account change for good. It is now a request like any other shared
-- setting: applied at once when nobody has to agree, or once they all did.
-- The conditions are checked when it is asked, and again when it applies: a
-- request that no longer holds is withdrawn. It cannot be undone.

alter type public.space_request_kind add value 'account_merge';

-- Refuses to merge p_account_id into p_into for p_user_id, whose bank must
-- feed the first one: for common accounts without an IBAN. Two different
-- IBANs, currencies or account types are refused.
create function private.check_merge(
  p_account_id uuid,
  p_into uuid,
  p_user_id uuid
)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  account public.accounts;
  target public.accounts;
begin
  select a.* into account
  from public.accounts a
  join public.bank_connections c on c.id = a.connection_id
  join public.spaces s on s.id = a.owner_space_id
  where a.id = p_account_id
    and c.owner_id = p_user_id
    and s.kind = 'shared';
  if not found then
    raise exception 'account not found' using errcode = '42501';
  end if;
  select * into target from public.accounts
  where id = p_into
    and owner_space_id = account.owner_space_id
    and connection_id is not null
    and id <> account.id;
  if not found then
    raise exception 'account not found' using errcode = '42501';
  end if;
  if private.fed_by(target.id, account.connection_id)
    or exists (
      select 1 from public.account_sources s
      where s.account_id = account.id
    )
    or account.is_card <> target.is_card
    or account.currency <> target.currency
    or (
      exists (select 1 from private.identities_of(account.id))
      and exists (select 1 from private.identities_of(target.id))
      and not exists (
        select 1 from private.identities_of(account.id) i
        where i in (select private.identities_of(target.id))
      )
    )
  then
    raise exception 'these are different accounts' using errcode = '22023';
  end if;
end;
$$;

revoke execute on function private.check_merge(uuid, uuid, uuid)
from public, anon, authenticated;

-- Same contract; a merge that no longer holds (an account left the space, or
-- its IBAN became known) is withdrawn instead of applied.
create or replace function private.settle_request(p_request_id uuid)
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

  if request.kind = 'account_merge' then
    begin
      perform private.check_merge(
        (request.payload ->> 'account_id')::uuid,
        (request.payload ->> 'into_id')::uuid,
        request.created_by
      );
    exception when insufficient_privilege or invalid_parameter_value then
      update public.space_requests
      set status = 'cancelled', decided_at = now(),
        decided_by = (select auth.uid())
      where id = request.id;
      return;
    end;
    perform private.merge_account(
      (request.payload ->> 'account_id')::uuid,
      (request.payload ->> 'into_id')::uuid
    );
  else
    before_state := private.request_previous(
      request.space_id, request.kind, request.payload);
    created := private.apply_payload(
      request.space_id, request.kind, request.payload);
  end if;
  update public.space_requests
  set status = 'applied', previous = before_state,
    target_id = coalesce(created, (request.payload ->> 'provision_id')::uuid,
      (request.payload ->> 'rule_id')::uuid),
    decided_at = now(), decided_by = (select auth.uid())
  where id = request.id;
end;
$$;

-- Says that p_account_id, a common account the caller's bank feeds, is the
-- same account as p_into, another common bank account of its space, and asks
-- the other members to agree; the last request for an account replaces the
-- one that waited. The payload keeps the names: the first account is gone
-- once merged.
create or replace function public.merge_common_account(
  p_account_id uuid,
  p_into uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts;
begin
  perform private.check_merge(p_account_id, p_into, (select auth.uid()));
  select * into account from public.accounts where id = p_account_id;
  update public.space_requests
  set status = 'cancelled', decided_at = now(),
    decided_by = (select auth.uid())
  where space_id = account.owner_space_id
    and kind = 'account_merge'
    and status = 'pending'
    and payload ->> 'account_id' = p_account_id::text;
  perform private.request_change(
    account.owner_space_id, 'account_merge', jsonb_build_object(
      'account_id', p_account_id,
      'account_name', account.name,
      'into_id', p_into,
      'into_name', (select a.name from public.accounts a where a.id = p_into)
    ));
end;
$$;

-- Same contract; accounts that became one do not come apart.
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
  where id = p_request_id and status = 'applied'
    and kind not in ('combined_view', 'account_merge')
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
