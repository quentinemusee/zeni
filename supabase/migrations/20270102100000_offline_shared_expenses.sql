-- Shared expenses and repayments made without a connection, sent when the
-- network returns: two more kinds for the changes of
-- 20261230100000_offline_changes.sql, with the same rules (once per id, a
-- word per outcome, values and never clocks, the online functions inside).
--
-- * `share`: how an expense of the caller is shared, as a wanted state.
--   Sharing it, stopping, and dividing it again are one kind: made one after
--   the other on the phone, only the last one is worth sending.
-- * `settle`: a repayment between two members. It adds something instead of
--   setting it, so it needs a guard against the same payment noted twice.
--
-- Two more words: `gone_space` (the group is gone, or the caller left it: a
-- hidden group answers like one that does not exist) and `gone_member`.
--
-- An app that does not know these kinds ignores them in offline_kinds().

alter table public.applied_changes
  drop constraint applied_changes_kind_check;
alter table public.applied_changes
  add constraint applied_changes_kind_check
  check (kind in ('sort', 'split', 'balance', 'share', 'settle'));

-- ---------------------------------------------------------------------------
-- Sharing an expense, dividing it again, stopping
-- ---------------------------------------------------------------------------

-- How a transaction is shared now: {space_id, amount_cents, shares:
-- [{user_id, amount_cents}]}, or {} when it is not.
create function private.current_sharing(p_transaction_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select jsonb_build_object(
       'space_id', e.space_id,
       'amount_cents', e.amount_cents,
       'shares', (
         select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', s.user_id, 'amount_cents', s.amount_cents)), '[]'::jsonb)
         from public.shared_expense_shares s
         where s.transaction_id = e.transaction_id
       ))
     from public.shared_expenses e
     where e.transaction_id = p_transaction_id),
    '{}'::jsonb
  );
$$;

-- Whether two lists of [{user_id, amount_cents}] give the same parts. A part
-- of nothing is no part.
create function private.same_shares(p_one jsonb, p_other jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select
    (select coalesce(array_agg(x.user_id || ' ' || x.amount_cents
              order by x.user_id, x.amount_cents), '{}')
     from jsonb_to_recordset(p_one) as x (user_id uuid, amount_cents bigint)
     where x.amount_cents <> 0)
    = (select coalesce(array_agg(x.user_id || ' ' || x.amount_cents
                order by x.user_id, x.amount_cents), '{}')
       from jsonb_to_recordset(p_other) as x (user_id uuid, amount_cents bigint)
       where x.amount_cents <> 0);
$$;

-- Whether p_current (see private.current_sharing) is what p_other says; the
-- parts only count when p_other gives them.
create function private.same_sharing(p_current jsonb, p_other jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select
    (p_current ->> 'space_id')::uuid
      is not distinct from (p_other ->> 'space_id')::uuid
    and (p_current ->> 'amount_cents')::bigint
      is not distinct from (p_other ->> 'amount_cents')::bigint
    and (
      coalesce(p_other -> 'shares', 'null'::jsonb) = 'null'::jsonb
      or private.same_shares(
        coalesce(p_current -> 'shares', '[]'::jsonb), p_other -> 'shares')
    );
$$;

create function private.share_once(
  p_transaction_id uuid,
  p_sharing jsonb,
  p_seen jsonb
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid := (p_sharing ->> 'space_id')::uuid;
  amount bigint := (p_sharing ->> 'amount_cents')::bigint;
  shares jsonb := nullif(p_sharing -> 'shares', 'null'::jsonb);
  wanted jsonb;
  sharing jsonb;
  tx_currency text;
  shareable boolean := true;
  category uuid;
begin
  -- Missing, replaced by the bank, moved to a common space, or of someone
  -- else: the same word.
  begin
    perform private.own_shareable_transaction(p_transaction_id);
  exception
    when sqlstate '42501' then
      return 'gone_transaction';
    -- Recognised as a transfer meanwhile: it may still stop being shared.
    when sqlstate '22023' then
      shareable := false;
  end;
  -- Two changes of one transaction take turns.
  select currency into tx_currency
  from public.transactions where id = p_transaction_id for update;
  if not found then
    return 'gone_transaction';
  end if;
  sharing := private.current_sharing(p_transaction_id);

  if target_space is null then
    if sharing = '{}'::jsonb then
      return 'applied';
    end if;
    if p_seen is not null and not private.same_sharing(sharing, p_seen) then
      return 'kept';
    end if;
    perform public.unshare_expense(p_transaction_id);
    return 'applied';
  end if;

  if not public.is_space_member(target_space)
    or not private.is_shared(target_space)
  then
    return 'gone_space';
  end if;
  if exists (
    select from jsonb_to_recordset(shares) as x (user_id uuid)
    where not exists (
      select from public.space_members m
      where m.space_id = target_space and m.user_id = x.user_id
    )
  ) then
    return 'gone_member';
  end if;

  -- Without parts, those of the group today.
  wanted := p_sharing || jsonb_build_object('shares', coalesce(
    shares,
    (select jsonb_agg(jsonb_build_object(
       'user_id', d.user_id, 'amount_cents', d.amount_cents))
     from private.default_shares(target_space, amount) d)));
  if private.same_sharing(sharing, wanted) then
    return 'applied';
  end if;
  if p_seen is not null and not private.same_sharing(sharing, p_seen) then
    return 'kept';
  end if;
  if not shareable or p_sharing ->> 'currency' is distinct from tx_currency then
    return 'refused';
  end if;

  begin
    if (sharing ->> 'space_id')::uuid = target_space then
      if (sharing ->> 'amount_cents')::bigint = amount then
        -- The parts alone: the category and the debt mode stay.
        perform public.set_shared_expense_shares(p_transaction_id, shares);
        return 'applied';
      end if;
      -- Another amount in the same group: the category its members gave it
      -- stays.
      select s.category_id into category
      from public.transaction_splits s
      where s.transaction_id = p_transaction_id and s.space_id = target_space
      order by abs(s.amount_cents) desc, s.id
      limit 1;
    end if;
    -- As online: an expense stops being shared before it is shared otherwise.
    if sharing <> '{}'::jsonb then
      perform public.unshare_expense(p_transaction_id);
    end if;
    perform public.share_expense(
      p_transaction_id, target_space, amount, category, shares);
  exception when sqlstate '22023' then
    -- The group ignores shared expenses now, the parts do not add up, the
    -- amount is out of the transaction. The block undoes what it did.
    return 'refused';
  end;
  return 'applied';
end;
$$;

-- Shares an expense of the caller as share_expense, set_shared_expense_shares
-- and unshare_expense do, once per p_operation_id. p_sharing is the state
-- wanted, {space_id, amount_cents, currency, shares: [{user_id,
-- amount_cents}]} ({} not to share it; without shares, the default split of
-- the group); p_seen is the state the phone showed, the same way (its shares
-- may be left out), null forces the change over one made elsewhere.
create function public.share_expense_once(
  p_operation_id uuid,
  p_made_by uuid,
  p_transaction_id uuid,
  p_sharing jsonb,
  p_seen jsonb default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  word text;
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_made_by is distinct from (select auth.uid()) then
    return 'not_yours';
  end if;
  word := private.claim_change(p_operation_id, 'share');
  if word is not null then
    return word;
  end if;
  return private.answer_change(
    p_operation_id,
    private.share_once(
      p_transaction_id, p_sharing, nullif(p_seen, 'null'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Repayments
-- ---------------------------------------------------------------------------

create function private.settle_once(
  p_space_id uuid,
  p_from uuid,
  p_to uuid,
  p_amount_cents bigint,
  p_currency text,
  p_seen uuid[]
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  mine boolean;
begin
  if not public.is_space_member(p_space_id)
    or not private.is_shared(p_space_id)
  then
    return 'gone_space';
  end if;
  -- The repayments of a group take turns: writing one, online or from a bank,
  -- holds a key share of its space, which waits for this lock. What follows
  -- then sees it.
  perform 1 from public.spaces where id = p_space_id for update;
  if exists (
    select from unnest(array[p_from, p_to]) as x (user_id)
    where not exists (
      select from public.space_members m
      where m.space_id = p_space_id and m.user_id = x.user_id
    )
  ) then
    return 'gone_member';
  end if;

  -- A repayment between the same two people that the phone had not shown: the
  -- caller's own one of the same amount is this one (an answer that got lost,
  -- another phone); any other, noted by someone else or recognised from a
  -- transfer, may be the same payment: the user tells.
  select bool_or(s.created_by is not distinct from (select auth.uid())
      and s.amount_cents = p_amount_cents)
  into mine
  from public.settlements s
  where s.space_id = p_space_id
    and s.from_user = p_from
    and s.to_user = p_to
    and s.currency = p_currency
    and s.id <> all (coalesce(p_seen, '{}'));
  if mine then
    return 'applied';
  elsif not mine then
    return 'kept';
  end if;

  begin
    perform public.record_settlement(
      p_space_id, p_from, p_to, p_amount_cents, p_currency);
  exception when sqlstate '22023' or check_violation then
    return 'refused';
  end;
  return 'applied';
end;
$$;

-- Records a repayment as record_settlement does, once per p_operation_id.
-- p_seen holds the repayments from p_from to p_to that the phone showed when
-- the user noted this one (null: none). There is no way to force it: to note
-- it despite another one, p_seen names that one, so that a third stays
-- noticed.
create function public.record_settlement_once(
  p_operation_id uuid,
  p_made_by uuid,
  p_space_id uuid,
  p_from uuid,
  p_to uuid,
  p_amount_cents bigint,
  p_currency text,
  p_seen uuid[] default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  word text;
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_made_by is distinct from (select auth.uid()) then
    return 'not_yours';
  end if;
  word := private.claim_change(p_operation_id, 'settle');
  if word is not null then
    return word;
  end if;
  return private.answer_change(
    p_operation_id,
    private.settle_once(
      p_space_id, p_from, p_to, p_amount_cents, p_currency, p_seen));
end;
$$;

-- ---------------------------------------------------------------------------
-- What this server takes late
-- ---------------------------------------------------------------------------

create or replace function public.offline_kinds()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['sort', 'split', 'balance', 'read', 'share', 'settle'];
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function
  private.current_sharing(uuid),
  private.same_shares(jsonb, jsonb),
  private.same_sharing(jsonb, jsonb),
  private.share_once(uuid, jsonb, jsonb),
  private.settle_once(uuid, uuid, uuid, bigint, text, uuid[])
from public, anon, authenticated;

revoke execute on function
  public.share_expense_once(uuid, uuid, uuid, jsonb, jsonb),
  public.record_settlement_once(
    uuid, uuid, uuid, uuid, uuid, bigint, text, uuid[])
from public, anon;

grant execute on function
  public.share_expense_once(uuid, uuid, uuid, jsonb, jsonb),
  public.record_settlement_once(
    uuid, uuid, uuid, uuid, uuid, bigint, text, uuid[])
to authenticated;
