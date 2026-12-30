-- Changes made without a connection, sent when the network returns.
--
-- The phone keeps a few daily gestures while it is offline (sorting a
-- transaction, splitting it, noting the balance of an account kept by hand,
-- reading its alerts) and sends them later, perhaps twice when an answer got
-- lost, perhaps after someone else changed the same row. Each change carries
-- an id made by the phone. The functions below:
--
-- * apply a change once: asked again with the same id, they answer the same
--   word and write nothing;
-- * answer a word instead of raising for what the phone must tell the user:
--   `applied`, `kept` (a choice made by hand elsewhere stays), `gone_transaction`,
--   `gone_category`, `gone_account`, `refused`, `not_yours`;
-- * compare values, never clocks: what the phone had on screen (`p_seen`)
--   against the row now;
-- * call the functions the app uses online, so every rule of theirs holds.
--
-- Anything else raises as before and stores nothing: the phone asks again.
-- Reading the alerts needs nothing new: mark_notifications_read(p_until) is
-- already safe when it arrives late or twice.

-- ---------------------------------------------------------------------------
-- The changes already answered
-- ---------------------------------------------------------------------------

-- One row per change a user sent: the word it got. Nobody reads it but the
-- functions below; it is never purged, a phone may ask again after months.
create table public.applied_changes (
  user_id uuid not null references public.profiles (id) on delete cascade,
  operation_id uuid not null,
  kind text not null check (kind in ('sort', 'split', 'balance')),
  outcome text not null,
  applied_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

alter table public.applied_changes enable row level security;

-- No policy: the answers are given by the functions only.
revoke all on public.applied_changes from anon, authenticated;

-- The word already given to this change of the caller, or null when it is
-- new: the change is then claimed, and private.answer_change stores its word.
-- Claim and effect share one transaction: an error leaves no claim.
create function private.claim_change(p_operation_id uuid, p_kind text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  known public.applied_changes;
begin
  -- A second call with the same id waits here for the first one to end.
  insert into public.applied_changes (user_id, operation_id, kind, outcome)
  values ((select auth.uid()), p_operation_id, p_kind, 'claimed')
  on conflict (user_id, operation_id) do nothing;
  if found then
    return null;
  end if;

  select * into strict known from public.applied_changes
  where user_id = (select auth.uid()) and operation_id = p_operation_id;
  if known.kind <> p_kind then
    raise exception 'this id belongs to another kind of change'
      using errcode = '22023';
  end if;
  return known.outcome;
end;
$$;

create function private.answer_change(p_operation_id uuid, p_word text)
returns text
language sql
security definer
set search_path = ''
as $$
  update public.applied_changes
  set outcome = p_word
  where user_id = (select auth.uid()) and operation_id = p_operation_id
  returning outcome;
$$;

-- ---------------------------------------------------------------------------
-- What the phone had seen against the row now
-- ---------------------------------------------------------------------------

-- The parts of a transaction that sorting or splitting it in p_space_id
-- replaces, as [{category_id, amount_cents, manual}].
create function private.current_parts(p_transaction_id uuid, p_space_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    jsonb_agg(jsonb_build_object(
      'category_id', s.category_id,
      'amount_cents', s.amount_cents,
      'manual', s.source = 'manual'
    )),
    '[]'::jsonb
  )
  from public.transaction_splits s
  where s.transaction_id = p_transaction_id and s.space_id = p_space_id;
$$;

-- Whether p_current holds the parts of p_other, both [{category_id,
-- amount_cents}]: the same categories as many times, and the same amounts
-- unless a part of p_other gives none (a category alone was on screen).
create function private.same_parts(p_current jsonb, p_other jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select
    (select coalesce(array_agg(x.category_id order by x.category_id), '{}')
     from jsonb_to_recordset(p_current) as x (category_id uuid))
    = (select coalesce(array_agg(x.category_id order by x.category_id), '{}')
       from jsonb_to_recordset(p_other) as x (category_id uuid))
    and (
      exists (
        select from jsonb_to_recordset(p_other) as x (amount_cents bigint)
        where x.amount_cents is null
      )
      or (select coalesce(
            array_agg(x.category_id || ' ' || x.amount_cents
              order by x.category_id, x.amount_cents),
            '{}')
          from jsonb_to_recordset(p_current)
            as x (category_id uuid, amount_cents bigint))
        = (select coalesce(
             array_agg(x.category_id || ' ' || x.amount_cents
               order by x.category_id, x.amount_cents),
             '{}')
           from jsonb_to_recordset(p_other)
             as x (category_id uuid, amount_cents bigint))
    );
$$;

-- Whether a part of p_parts (see private.current_parts) was chosen by hand.
create function private.has_manual_part(p_parts jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select exists (
    select from jsonb_to_recordset(p_parts) as x (manual boolean) where x.manual
  );
$$;

-- ---------------------------------------------------------------------------
-- Sorting
-- ---------------------------------------------------------------------------

create function private.sort_once(
  p_transaction_id uuid,
  p_category_id uuid,
  p_apply_to_past boolean,
  p_seen jsonb
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid;
  parts jsonb;
  already boolean;
begin
  -- Missing, replaced by the bank, moved, or out of reach: the same word, so
  -- that a hidden transaction answers like one that does not exist.
  begin
    target_space := private.visible_transaction_space(p_transaction_id);
  exception when sqlstate '42501' then
    return 'gone_transaction';
  end;
  -- Two changes of one transaction take turns.
  perform 1 from public.transactions where id = p_transaction_id for update;

  begin
    perform private.check_space_category(target_space, p_category_id);
  exception when sqlstate '42501' then
    return 'gone_category';
  end;

  parts := private.current_parts(p_transaction_id, target_space);
  already := private.has_manual_part(parts)
    and private.same_parts(
      parts, jsonb_build_array(jsonb_build_object('category_id', p_category_id)));
  -- Already there by hand: nothing to write, the rule does not count twice.
  -- Unless the identical past transactions are asked for too: they are still
  -- to reach, and online the same request learns and reaches them.
  if already and not coalesce(p_apply_to_past, false) then
    return 'applied';
  end if;
  -- Someone chose by hand since the phone looked: their choice stays. What a
  -- rule or the bank sorted since gives way.
  if not already
    and p_seen is not null
    and private.has_manual_part(parts)
    and not private.same_parts(parts, p_seen)
  then
    return 'kept';
  end if;

  begin
    perform public.set_transaction_category(
      p_transaction_id, p_category_id, true, coalesce(p_apply_to_past, false));
  exception when sqlstate '22023' then
    return 'refused';
  end;
  return 'applied';
end;
$$;

-- Sorts a transaction as set_transaction_category does (the rule is learnt),
-- once per p_operation_id. p_seen is what the phone showed when the user
-- chose, [{category_id, amount_cents}] ([] when it was to sort, amount_cents
-- may be left out); null forces the change over a choice made by hand.
create function public.sort_transaction_once(
  p_operation_id uuid,
  p_made_by uuid,
  p_transaction_id uuid,
  p_category_id uuid,
  p_apply_to_past boolean default false,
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
  -- Kept on this phone by someone else: nothing is done, nothing is stored.
  if p_made_by is distinct from (select auth.uid()) then
    return 'not_yours';
  end if;
  word := private.claim_change(p_operation_id, 'sort');
  if word is not null then
    return word;
  end if;
  return private.answer_change(
    p_operation_id,
    private.sort_once(
      p_transaction_id, p_category_id, p_apply_to_past,
      nullif(p_seen, 'null'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Splitting
-- ---------------------------------------------------------------------------

create function private.split_once(
  p_transaction_id uuid,
  p_splits jsonb,
  p_seen jsonb
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_space uuid;
  parts jsonb;
  part record;
  whole boolean := true;
begin
  begin
    target_space := private.visible_transaction_space(p_transaction_id);
  exception when sqlstate '42501' then
    return 'gone_transaction';
  end;
  perform 1 from public.transactions where id = p_transaction_id for update;

  for part in
    select * from jsonb_to_recordset(p_splits)
      as x (category_id uuid, amount_cents bigint)
  loop
    begin
      perform private.check_space_category(target_space, part.category_id);
    exception when sqlstate '42501' then
      return 'gone_category';
    end;
    whole := whole and part.amount_cents is not null;
  end loop;

  parts := private.current_parts(p_transaction_id, target_space);
  if whole
    and private.has_manual_part(parts)
    and private.same_parts(parts, p_splits)
  then
    return 'applied';
  end if;
  if p_seen is not null
    and private.has_manual_part(parts)
    and not private.same_parts(parts, p_seen)
  then
    return 'kept';
  end if;

  -- Parts that no longer add up (the expense was shared meanwhile), a wrong
  -- sign, no part at all.
  begin
    perform public.split_transaction(p_transaction_id, p_splits);
  exception when sqlstate '22023' then
    return 'refused';
  end;
  return 'applied';
end;
$$;

-- Splits a transaction as split_transaction does, once per p_operation_id.
-- p_splits and p_seen are [{category_id, amount_cents}]; p_seen as in
-- sort_transaction_once.
create function public.split_transaction_once(
  p_operation_id uuid,
  p_made_by uuid,
  p_transaction_id uuid,
  p_splits jsonb,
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
  word := private.claim_change(p_operation_id, 'split');
  if word is not null then
    return word;
  end if;
  return private.answer_change(
    p_operation_id,
    private.split_once(
      p_transaction_id, p_splits, nullif(p_seen, 'null'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- The balance of an account kept by hand
-- ---------------------------------------------------------------------------

create function private.balance_once(
  p_account_id uuid,
  p_balance_cents bigint,
  p_seen_cents bigint,
  p_seen_at timestamptz
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.accounts;
begin
  begin
    target := private.lock_manual_account(p_account_id);
  exception
    -- Deleted, moved out of reach, or the caller left its space.
    when sqlstate '42501' then
      return 'gone_account';
    -- A bank gives its balance now.
    when sqlstate '22023' then
      return 'refused';
  end;

  if target.balance_cents = p_balance_cents then
    return 'applied';
  end if;
  if p_seen_cents is not null and target.balance_cents <> p_seen_cents then
    return 'kept';
  end if;

  -- The balance alone: the name and the kind on the phone may be old. It is
  -- the balance of the moment the user noted it (private.counted_until reads
  -- that day), never of a moment to come, and always after the one it
  -- replaces: an import undone later leaves it alone.
  update public.accounts
  set balance_cents = p_balance_cents,
      balance_at = greatest(
        target.balance_at + interval '1 microsecond',
        least(coalesce(p_seen_at, now()), now())
      )
  where id = p_account_id;
  return 'applied';
end;
$$;

-- Notes the balance of a manual account, once per p_operation_id.
-- p_seen_cents is the balance the phone showed (null forces the change),
-- p_seen_at the moment the user noted the new one.
create function public.set_manual_balance_once(
  p_operation_id uuid,
  p_made_by uuid,
  p_account_id uuid,
  p_balance_cents bigint,
  p_seen_cents bigint default null,
  p_seen_at timestamptz default null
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
  word := private.claim_change(p_operation_id, 'balance');
  if word is not null then
    return word;
  end if;
  return private.answer_change(
    p_operation_id,
    private.balance_once(
      p_account_id, p_balance_cents, p_seen_cents, p_seen_at));
end;
$$;

-- ---------------------------------------------------------------------------
-- What this server takes late
-- ---------------------------------------------------------------------------

-- The kinds of change the app may keep while offline. A server without this
-- function takes none; a kind is added here with the function that takes it.
-- `read` is mark_notifications_read.
create function public.offline_kinds()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['sort', 'split', 'balance', 'read'];
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function
  private.claim_change(uuid, text),
  private.answer_change(uuid, text),
  private.current_parts(uuid, uuid),
  private.same_parts(jsonb, jsonb),
  private.has_manual_part(jsonb),
  private.sort_once(uuid, uuid, boolean, jsonb),
  private.split_once(uuid, jsonb, jsonb),
  private.balance_once(uuid, bigint, bigint, timestamptz)
from public, anon, authenticated;

revoke execute on function
  public.sort_transaction_once(uuid, uuid, uuid, uuid, boolean, jsonb),
  public.split_transaction_once(uuid, uuid, uuid, jsonb, jsonb),
  public.set_manual_balance_once(uuid, uuid, uuid, bigint, bigint, timestamptz),
  public.offline_kinds()
from public, anon;

grant execute on function
  public.sort_transaction_once(uuid, uuid, uuid, uuid, boolean, jsonb),
  public.split_transaction_once(uuid, uuid, uuid, jsonb, jsonb),
  public.set_manual_balance_once(uuid, uuid, uuid, bigint, bigint, timestamptz),
  public.offline_kinds()
to authenticated;
