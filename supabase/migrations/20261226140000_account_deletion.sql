-- Milestone 8: deleting an account.
--
-- The Edge Function `delete-account` revokes the bank consents, calls
-- `prepare_account_deletion`, then deletes the auth user: the foreign keys
-- take nearly everything of theirs along. Before that, the function does
-- what they cannot:
--
-- * leave the shared spaces, with the outcome of `leave_space`;
-- * take the member out of the expenses shared in every space they ever
--   were in, while the balances between the others stay right;
-- * remove their banks, with the words learned from their labels;
-- * remove their id and their name where no foreign key reaches.
--
-- It is one transaction, and finds nothing left to do when called again:
-- an interrupted deletion is simply started again.

-- Takes p_user_id out of the shared expenses of a space.
--
-- What they owed or were owed ends, as if the plan that settles the space
-- (see settle_plan) had been paid on their side: the balances of the others
-- must come out as after these payments. Their expenses and settlements go.
-- Their shares of the others' expenses go to who paid, unless a balance
-- calls for someone else: Bob owes them 30, they owe Alice 30, Bob paid
-- Alice, so Bob did bear their share of Alice's expense. What shares cannot
-- carry becomes a settlement between two others: Bob owes Alice 30, Alice
-- owes them 30, Bob paid them, so Bob did pay Alice.
create function private.forget_member_expenses(
  p_user_id uuid,
  p_space_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  share record;
  bearer record;
  rest bigint;
  part bigint;
begin
  insert into public.settlements
    (space_id, from_user, to_user, amount_cents, currency)
  select p_space_id, p.from_user, p.to_user, p.amount_cents, p.currency
  from private.settle_plan(p_space_id) p
  where p_user_id in (p.from_user, p.to_user);

  -- What each balance still has to gain or lose: the sum of these rows.
  create temporary table balance_gaps on commit drop as
  select n.currency, n.user_id, n.net_cents as cents
  from private.space_nets(p_space_id) n;

  delete from public.settlements x
  where x.space_id = p_space_id and p_user_id in (x.from_user, x.to_user);
  perform private.take_back_expense(e.transaction_id)
  from public.shared_expenses e
  where e.space_id = p_space_id and e.payer_id = p_user_id;

  insert into pg_temp.balance_gaps
  select n.currency, n.user_id, -n.net_cents
  from private.space_nets(p_space_id) n;

  for share in
    select s.transaction_id, s.amount_cents, t.currency, e.payer_id,
      e.balanced
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
    join public.transactions t on t.id = e.transaction_id
    where e.space_id = p_space_id and s.user_id = p_user_id
    order by t.booked_at, t.id
  loop
    delete from public.shared_expense_shares s
    where s.transaction_id = share.transaction_id and s.user_id = p_user_id;

    -- Up to what their balance calls for, who paid then the others; what
    -- is left to who paid.
    rest := share.amount_cents;
    for bearer in
      select g.user_id, abs(sum(g.cents))::bigint as up_to,
        case when g.user_id = share.payer_id then 1 else 2 end as rank
      from pg_temp.balance_gaps g
      where share.balanced
        and g.currency = share.currency
        and g.user_id <> p_user_id
      group by g.user_id
      having sign(sum(g.cents)) = sign(share.amount_cents)
      union all
      select share.payer_id, abs(share.amount_cents), 3
      order by rank, up_to desc, user_id
    loop
      exit when rest = 0;
      part := sign(rest)::bigint * least(abs(rest), bearer.up_to);
      insert into public.shared_expense_shares as s
        (transaction_id, user_id, amount_cents)
      values (share.transaction_id, bearer.user_id, part)
      on conflict (transaction_id, user_id) do update
      set amount_cents = s.amount_cents + excluded.amount_cents;
      insert into pg_temp.balance_gaps
      select share.currency, bearer.user_id, -part where share.balanced;
      rest := rest - part;
    end loop;
  end loop;

  -- The balances to raise and those to lower add up to the same: laid end
  -- to end, the ones pay the others where they overlap.
  insert into public.settlements
    (space_id, from_user, to_user, amount_cents, currency)
  with gaps as (
    select g.currency, g.user_id, sum(g.cents)::bigint as cents
    from pg_temp.balance_gaps g
    where g.user_id <> p_user_id
    group by g.currency, g.user_id
    having sum(g.cents) <> 0
  ),
  laid as (
    select g.currency, g.user_id, g.cents > 0 as pays,
      (sum(abs(g.cents)) over w - abs(g.cents))::bigint as starts,
      (sum(abs(g.cents)) over w)::bigint as ends
    from gaps g
    window w as (partition by g.currency, g.cents > 0 order by g.user_id)
  )
  select p_space_id, f.user_id, t.user_id,
    least(f.ends, t.ends) - greatest(f.starts, t.starts), f.currency
  from laid f
  join laid t on t.currency = f.currency
    and f.pays and not t.pays
    and least(f.ends, t.ends) > greatest(f.starts, t.starts);

  drop table pg_temp.balance_gaps;
end;
$$;

-- A default split ({"split": {user_id: percent}}, see set_expense_split)
-- without a member; the others keep their percents, which only count
-- relative to each other.
create function private.split_without(p_state jsonb, p_user_id uuid)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case when p_state -> 'split' ? p_user_id::text
    then jsonb_set(p_state, '{split}', coalesce(
      nullif((p_state -> 'split') - p_user_id::text, '{}'), 'null'))
    else p_state
  end;
$$;

-- Leaves nothing of p_user_id that deleting the auth user would not take
-- along, nor anything that would spoil the data of the others.
create function public.prepare_account_deletion(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  banks text[] := array(
    select distinct c.institution_name from public.bank_connections c
    where c.owner_id = p_user_id
    order by 1
  );
begin
  -- Not while one of these banks syncs (see bank_ingest_transactions).
  perform pg_advisory_xact_lock(
    hashtext('bank_ingest_transactions'), hashtext(b.name)
  )
  from unnest(banks) as b (name);

  perform private.leave_space_as(p_user_id, m.space_id)
  from public.space_members m
  join public.spaces s on s.id = m.space_id and s.kind = 'shared'
  where m.user_id = p_user_id;

  perform private.forget_member_expenses(p_user_id, x.space_id)
  from (
    select e.space_id from public.shared_expenses e
    where e.payer_id = p_user_id
    union
    select e.space_id
    from public.shared_expense_shares s
    join public.shared_expenses e on e.transaction_id = s.transaction_id
    where s.user_id = p_user_id
    union
    select x.space_id from public.settlements x
    where p_user_id in (x.from_user, x.to_user)
  ) x;

  -- The words of a bank (see label_noise) are measured again without
  -- their labels, and forgotten when nobody uses the bank any more: theirs
  -- also come from the banks they had unlinked.
  delete from public.bank_connections where owner_id = p_user_id;
  perform private.recategorize_signatures(private.refresh_signatures(b.name))
  from unnest(banks) as b (name);
  delete from private.label_noise w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );
  delete from private.label_context w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );
  delete from private.label_reference_lines w
  where not exists (
    select 1 from public.bank_connections c
    where c.institution_name = w.institution_name
  );

  update public.spaces s
  set expense_split = nullif(s.expense_split - p_user_id::text, '{}')
  where s.expense_split ? p_user_id::text;
  update public.space_requests r
  set payload = private.split_without(r.payload, p_user_id),
      previous = private.split_without(r.previous, p_user_id)
  where r.payload -> 'split' ? p_user_id::text
    or r.previous -> 'split' ? p_user_id::text;
  update public.notifications n
  set payload = jsonb_set(n.payload, '{author_name}', 'null')
  from public.space_requests r
  where r.id = n.request_id and r.created_by = p_user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke execute on function
  private.forget_member_expenses(uuid, uuid),
  private.split_without(jsonb, uuid),
  public.prepare_account_deletion(uuid)
from public, anon, authenticated;

grant execute on function public.prepare_account_deletion(uuid)
to service_role;
