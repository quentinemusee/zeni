-- Milestone 8: leaving a space, as a private function.
--
-- Deleting an account makes its owner leave their shared spaces exactly like
-- `leave_space`: its steps now take the member who leaves. Two defects go
-- on the way:
--
-- * A budget, provision or rule change that only waited for who left was
--   applied after the departure, with the rights of someone who was no
--   longer a member: leaving failed. It now applies just before.
-- * The last member to leave deletes the space, and with it the parts
--   counted there of the expenses still shared: their transactions stayed
--   without any part until the next sync. The payers now get them back
--   first.

-- The whole transaction of a shared expense returns to the space of its
-- account, categorized again automatically.
create function private.take_back_expense(p_transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  personal_space uuid;
  tx public.transactions;
begin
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

-- Same contract.
create or replace function public.unshare_expense(p_transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.shared_expenses e
    where e.transaction_id = p_transaction_id
      and e.payer_id = (select auth.uid())
  ) then
    raise exception 'shared expense not found' using errcode = '42501';
  end if;
  perform private.take_back_expense(p_transaction_id);
end;
$$;

-- Makes p_user_id leave the shared space p_space_id they are a member of.
create function private.leave_space_as(p_user_id uuid, p_space_id uuid)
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

-- Same contract.
create or replace function public.leave_space(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_space_member(p_space_id) or not exists (
    select 1 from public.spaces s
    where s.id = p_space_id and s.kind = 'shared'
  ) then
    raise exception 'space not found' using errcode = '42501';
  end if;
  perform private.leave_space_as((select auth.uid()), p_space_id);
end;
$$;

revoke execute on function
  private.take_back_expense(uuid),
  private.leave_space_as(uuid, uuid)
from public, anon, authenticated;
