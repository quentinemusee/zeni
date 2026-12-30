-- What all users share on the server is not at the mercy of one of them.
--
-- * The phones of a user are counted, and a push never goes to more of them
--   than that: one user no longer fills a push run that serves everybody.
-- * A push that waits is not sent once its transaction is hidden from the
--   person it was written for; a run that is cut short gives back what it had
--   no time to send.
-- * The file of a member no longer takes the lock of a bank, nor measures the
--   bank again: the words and the signatures of a bank come from what the
--   bank gave, and the lines of a file are read with them as they are.
-- * A new subscription is new for a space whatever the other spaces know.
-- * What a user may store has a ceiling: lines from files, accounts kept by
--   hand.
-- * A name that is shown to other members has the length the app gives it.

-- ---------------------------------------------------------------------------
-- Ceilings: far above what a household needs
-- ---------------------------------------------------------------------------

-- The phones a user receives pushes on.
create function private.devices_max()
returns integer
language sql
immutable
set search_path = ''
as $$ select 10 $$;

-- The lines a user brought from files that are still stored: ten years of
-- five busy accounts.
create function private.imported_lines_max()
returns integer
language sql
immutable
set search_path = ''
as $$ select 100000 $$;

-- The accounts kept by hand in one space.
create function private.manual_accounts_max()
returns integer
language sql
immutable
set search_path = ''
as $$ select 50 $$;

-- ---------------------------------------------------------------------------
-- Names shown to other members
-- ---------------------------------------------------------------------------

-- A name as it may be stored: one line, 50 characters as in the app.
create function private.clean_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select left(btrim(regexp_replace(p_name, '[[:cntrl:]]+', ' ', 'g')), 50);
$$;

update public.profiles
set display_name = private.clean_name(display_name)
where display_name <> private.clean_name(display_name);

alter table public.profiles
  add constraint profiles_display_name_check check (
    length(display_name) <= 50 and display_name !~ '[[:cntrl:]]'
  );

-- Same contract; the name the sign-in gives is cut like one typed in the app.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  personal_space_id uuid;
begin
  insert into public.profiles (id, display_name, avatar_url)
  values (
    new.id,
    private.clean_name(coalesce(
      nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''),
      nullif(btrim(new.raw_user_meta_data ->> 'name'), ''),
      split_part(coalesce(new.email, ''), '@', 1)
    )),
    coalesce(
      new.raw_user_meta_data ->> 'avatar_url',
      new.raw_user_meta_data ->> 'picture'
    )
  );

  insert into public.spaces (kind, personal_owner_id)
  values ('personal', new.id)
  returning id into personal_space_id;

  insert into public.space_members (space_id, user_id, role)
  values (personal_space_id, new.id, 'owner');

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Devices
-- ---------------------------------------------------------------------------

-- Same contract; a user keeps the devices_max() phones seen last.
create or replace function public.register_device(p_token text, p_locale text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_token is null or length(p_token) not between 1 and 1024
    or p_locale is null or p_locale not in ('fr', 'en')
  then
    raise exception 'a device needs a token and a language, fr or en'
      using errcode = '22023';
  end if;
  insert into private.devices (token, user_id, locale)
  values (p_token, (select auth.uid()), p_locale)
  on conflict (token) do update
  set user_id = excluded.user_id, locale = excluded.locale, updated_at = now();

  delete from private.devices d
  where d.user_id = (select auth.uid())
    and d.token <> p_token
    and d.token not in (
      select o.token from private.devices o
      where o.user_id = (select auth.uid()) and o.token <> p_token
      order by o.updated_at desc, o.token
      limit private.devices_max() - 1
    );
end;
$$;

-- What was registered before the ceiling.
delete from private.devices d
using (
  select o.token,
    row_number() over (
      partition by o.user_id order by o.updated_at desc, o.token
    ) as rank
  from private.devices o
) ranked
where ranked.token = d.token and ranked.rank > private.devices_max();

-- ---------------------------------------------------------------------------
-- Pushing
-- ---------------------------------------------------------------------------

-- Whether p_user_id may read a transaction: the rule of the app
-- (transactions_select_visible), asked for someone else.
create function private.can_read_transaction_as(
  p_user_id uuid,
  p_transaction_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  claims text := private.act_as(p_user_id);
  result boolean;
begin
  select public.can_see_account(t.account_id)
    or public.sees_shared_expense(t.id)
  into result
  from public.transactions t where t.id = p_transaction_id;
  perform set_config('request.jwt.claims', claims, true);
  return coalesce(result, false);
end;
$$;

-- Same contract. A notification about a transaction that its user may no
-- longer read is taken with no phone: it is not pushed, now or later. A user
-- has at most devices_max() phones here, whatever the table holds.
create or replace function public.claim_notifications(
  p_limit integer default 100
)
returns table (
  id uuid,
  kind public.notification_kind,
  space_id uuid,
  payload jsonb,
  -- Null in a personal space.
  space_name text,
  -- The budget's category: a translation key, or the name a user gave it.
  category_key text,
  category_name text,
  discreet boolean,
  -- [{token, locale}]
  devices jsonb
)
language sql
security definer
set search_path = ''
as $$
  with picked as (
    select n.id
    from public.notifications n
    where n.pushed_at is null
      and n.read_at is null
      and n.created_at > now() - interval '24 hours'
    order by n.created_at, n.id
    limit p_limit
    for update skip locked
  ),
  claimed as (
    update public.notifications n
    set pushed_at = now()
    from picked
    where n.id = picked.id
    returning n.*
  )
  select c.id, c.kind, c.space_id, c.payload, s.name, k.name_key, k.name,
    coalesce(o.discreet, false),
    case
      when c.transaction_id is not null
        and not private.can_read_transaction_as(c.user_id, c.transaction_id)
      then '[]'::jsonb
      else coalesce((
        select jsonb_agg(
          jsonb_build_object('token', d.token, 'locale', d.locale)
          order by d.created_at, d.token
        )
        from (
          select x.token, x.locale, x.created_at
          from private.devices x
          where x.user_id = c.user_id
          order by x.updated_at desc, x.token
          limit private.devices_max()
        ) d
      ), '[]')
    end
  from claimed c
  left join public.notification_settings o on o.user_id = c.user_id
  left join public.spaces s on s.id = c.space_id
  left join public.categories k on k.id = (c.payload ->> 'category_id')::uuid
  order by c.created_at, c.id;
$$;

-- Gives back the notifications a push run claimed and had no time to send:
-- the next run takes them again.
create function public.release_notifications(p_ids uuid[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.notifications
  set pushed_at = null
  where id = any (p_ids) and pushed_at is not null;
$$;

-- ---------------------------------------------------------------------------
-- New subscriptions
-- ---------------------------------------------------------------------------

-- Same contract; what another space knows says nothing here. A subscription
-- is known when one of its payments, now in an account of this space, was
-- remembered: under another signature, or in the space the account left.
create or replace function private.notify_subscriptions(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  window_start date;
begin
  select public.budget_month_start(
    (private.current_budget_month(s.id) - interval '3 months')::date,
    s.budget_month_start_day
  ) into window_start
  from public.spaces s where s.id = p_space_id;

  with series as (
    select r.signature, r.currency, r.account_id, p.*
    from public.recurring_series(p_space_id) r
    cross join lateral (
      select min(t.booked_at) as first_booked_on,
        (array_agg(t.account_id order by t.booked_at, t.id))[1]
          as first_account_id,
        (array_agg(t.id order by t.booked_at desc, t.id desc))[1]
          as latest_id
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where a.owner_space_id = p_space_id
        and t.signature = r.signature
        and t.currency = r.currency
        and t.amount_cents < 0
        and t.status = 'booked'
        and t.mirror_of is null
    ) p
    where r.amount_cents < 0 and p.latest_id is not null
  ),
  recorded as (
    insert into private.known_series (
      space_id, signature, currency, transaction_id
    )
    select p_space_id, s.signature, s.currency, s.latest_id
    from series s
    on conflict do nothing
    returning signature, currency
  ),
  started as (
    select s.latest_id
    from series s
    join recorded r on r.signature = s.signature and r.currency = s.currency
    where s.first_booked_on >= window_start
      and exists (
        select 1 from private.series_baselines b
        where b.space_id = p_space_id and b.account_id = s.account_id
      )
      -- Known under another signature, or in the space the account left.
      and not exists (
        select 1
        from private.known_series k
        join public.transactions t on t.id = k.transaction_id
        join public.accounts a on a.id = t.account_id
        where t.signature = s.signature and t.currency = s.currency
          and a.owner_space_id = p_space_id
      )
      -- A month of history before the first payment, or earlier ones may
      -- simply be out of reach.
      and exists (
        select 1 from public.transactions t
        where t.account_id = s.first_account_id
          and t.booked_at <= s.first_booked_on - 35
      )
  )
  insert into public.notifications (user_id, space_id, kind, payload)
  select m.user_id, p_space_id, 'new_subscription',
    jsonb_build_object(
      'transaction_id', t.id,
      'label', coalesce(nullif(btrim(t.counterparty), ''), btrim(t.raw_label)),
      'amount_cents', t.amount_cents,
      'currency', t.currency
    )
  from started s
  join public.transactions t on t.id = s.latest_id
  join public.space_members m on m.space_id = p_space_id
  join public.notification_settings o
    on o.user_id = m.user_id and o.new_subscriptions
  on conflict do nothing;

  -- An account without any transaction still waits for its first import.
  insert into private.series_baselines (space_id, account_id)
  select a.owner_space_id, a.id
  from public.accounts a
  where a.owner_space_id = p_space_id
    and exists (select 1 from public.transactions t where t.account_id = a.id)
  on conflict do nothing;
end;
$$;

-- ---------------------------------------------------------------------------
-- The words of a bank come from the bank
-- ---------------------------------------------------------------------------

-- Same contract; a line from a file is not measured.
create or replace function private.refresh_label_noise(p_institution text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.label_noise where institution_name = p_institution;

  insert into private.label_noise (institution_name, token)
  with labels as (
    select distinct t.normalized_label as label
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
      and t.mirror_of is null
      and t.import_id is null
      and t.normalized_label <> ''
  ),
  total as (select count(*) as n from labels)
  select p_institution, w.token
  from labels l
  cross join lateral (
    select distinct unnest(string_to_array(l.label, ' ')) as token
  ) w
  cross join total
  where total.n >= private.noise_min_labels()
  group by w.token, total.n
  having count(*) * 100 >= total.n * private.noise_min_percent();
end;
$$;

-- Same contract; a line from a file is not measured.
create or replace function private.refresh_label_context(p_institution text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.label_context where institution_name = p_institution;

  insert into private.label_context (institution_name, token)
  with signatures as (
    select distinct private.label_without_noise(p_institution, t.normalized_label) as s
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.import_id is null
      and t.normalized_label <> ''
  ),
  words as (
    select w.token, w.position, split_part(s.s, ' ', 1) as head
    from signatures s
    cross join lateral unnest(string_to_array(s.s, ' '))
      with ordinality as w (token, position)
    where s.s is not null
  )
  select p_institution, w.token
  from words w
  group by w.token
  having count(*) filter (where w.position = 1) = 0
    and count(distinct w.head) >= private.context_min_heads();
end;
$$;

-- Same contract; a line from a file is not measured.
create or replace function private.refresh_label_reference_lines(
  p_institution text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.label_reference_lines
  where institution_name = p_institution;

  insert into private.label_reference_lines
    (institution_name, line_count, position)
  with lines as (
    select cardinality(t.remittance_lines) as line_count, x.position,
      public.normalize_label(x.line) as value
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    cross join lateral unnest(t.remittance_lines)
      with ordinality as x (line, position)
    where c.institution_name = p_institution
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and t.import_id is null
  ),
  values_count as (
    select l.line_count, l.position, l.value, count(*) as n
    from lines l
    group by l.line_count, l.position, l.value
  )
  select p_institution, v.line_count, v.position
  from values_count v
  group by v.line_count, v.position
  having sum(v.n) >= private.reference_min_transactions()
    and coalesce(sum(v.n) filter (where v.n = 1), 0) * 100
      >= sum(v.n) * private.reference_min_percent();
end;
$$;

-- The signatures of bank_signatures, for one account of the bank only when
-- p_account_id is given.
create function private.signatures_in(p_institution text, p_account_id uuid)
returns table (transaction_id uuid, signature text)
language sql
stable
security definer
set search_path = ''
as $$
  with tx as (
    select t.id, t.normalized_label, t.counterparty, t.remittance_lines
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
      and (p_account_id is null or a.id = p_account_id)
  ),
  -- The label without its reference lines, for the transactions that have
  -- some (variant 1), and the whole label (variant 2).
  labels as (
    select tx.id, 1 as variant,
      public.normalize_label(
        coalesce(string_agg(x.line, ' ' order by x.position) filter (
          where not exists (
            select 1 from private.label_reference_lines r
            where r.institution_name = p_institution
              and r.line_count = cardinality(tx.remittance_lines)
              and r.position = x.position
          )
        ), '')
      ) as label
    from tx
    cross join lateral unnest(tx.remittance_lines)
      with ordinality as x (line, position)
    where exists (
      select 1 from private.label_reference_lines r
      where r.institution_name = p_institution
        and r.line_count = cardinality(tx.remittance_lines)
    )
    group by tx.id, tx.remittance_lines
    union all
    select tx.id, 2, tx.normalized_label
    from tx
  ),
  -- Words without the bank's noise, numbered again from 1.
  words as materialized (
    select l.id, l.variant, w.token,
      row_number() over (
        partition by l.id, l.variant order by w.position
      ) as position,
      exists (
        select 1 from private.label_context x
        where x.institution_name = p_institution and x.token = w.token
      ) as is_context
    from labels l
    cross join lateral unnest(string_to_array(l.label, ' '))
      with ordinality as w (token, position)
    where w.token <> ''
      and not exists (
        select 1 from private.label_noise n
        where n.institution_name = p_institution and n.token = w.token
      )
  ),
  -- The last word that is not context; the first word always stays.
  kept as (
    select w.id, w.variant,
      greatest(coalesce(max(w.position) filter (where not w.is_context), 0), 1)
        as last_position
    from words w
    group by w.id, w.variant
  ),
  cleaned as (
    select w.id, w.variant,
      string_agg(w.token, ' ' order by w.position) as label
    from words w
    join kept k on k.id = w.id and k.variant = w.variant
    where w.position <= k.last_position
    group by w.id, w.variant
  ),
  candidates as (
    select c.id,
      min(c.label) filter (
        where c.variant = 1 and length(c.label) >= 3) as from_lines,
      min(c.label) filter (
        where c.variant = 2 and length(c.label) >= 3) as from_label
    from cleaned c
    group by c.id
  )
  select tx.id, case when length(s.signature) >= 3 then s.signature end
  from tx
  left join candidates c on c.id = tx.id
  cross join lateral (
    select coalesce(
      nullif(public.normalize_label(tx.counterparty), ''),
      c.from_lines,
      c.from_label
    ) as signature
  ) s;
$$;

-- Same contract.
create or replace function private.bank_signatures(p_institution text)
returns table (transaction_id uuid, signature text)
language sql
stable
security definer
set search_path = ''
as $$
  select x.transaction_id, x.signature
  from private.signatures_in(p_institution, null) x;
$$;

-- The contract of refresh_account_categories(uuid). When p_measure is false
-- the bank of the account is left alone: its words and the signatures of its
-- other accounts stay, and the lines a file gave to this account are read
-- with the words as they are. That is what follows a file.
create function private.refresh_account_categories(
  p_account_id uuid,
  p_measure boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account public.accounts%rowtype;
  institution text;
  affected text[];
begin
  select * into account from public.accounts where id = p_account_id;
  if not found then
    return;
  end if;

  if account.connection_id is not null then
    perform private.match_card_mirrors(account.connection_id);
    select c.institution_name into institution
    from public.bank_connections c where c.id = account.connection_id;
    if p_measure then
      affected := private.refresh_signatures(institution);
    else
      -- New lines: what they become is sorted everywhere below.
      update public.transactions t
      set signature = x.signature
      from private.signatures_in(institution, p_account_id) x
      where t.id = x.transaction_id
        and t.import_id is not null
        and t.signature is distinct from x.signature;
    end if;
  end if;
  perform private.match_transfers(account.owner_space_id);

  update public.transaction_splits s
  set category_id = private.system_category(a.owner_space_id, 'transfer')
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where s.transaction_id = t.id
    and a.owner_space_id = account.owner_space_id
    and t.transfer_pair_id is not null
    and s.source = 'auto'
    and s.category_id
      <> private.system_category(a.owner_space_id, 'transfer');

  create temporary table unsorted on commit drop as
  select t.id, t.amount_cents, t.normalized_label, t.signature,
    t.transfer_pair_id is not null as is_transfer
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  where a.owner_space_id = account.owner_space_id
    and t.mirror_of is null
    and not exists (
      select 1 from public.transaction_splits s where s.transaction_id = t.id
    );

  with labels as (
    select distinct u.normalized_label, u.signature, u.is_transfer
    from pg_temp.unsorted u
  ),
  sorted as materialized (
    select l.*, private.auto_category(
      account.owner_space_id, l.normalized_label, l.is_transfer, l.signature
    ) as category_id
    from labels l
  )
  insert into public.transaction_splits
    (transaction_id, category_id, amount_cents, space_id, source)
  select u.id, s.category_id, u.amount_cents, account.owner_space_id, 'auto'
  from pg_temp.unsorted u
  join sorted s on s.normalized_label = u.normalized_label
    and s.is_transfer = u.is_transfer
    and s.signature is not distinct from u.signature;

  -- New transactions can make a signature shared: their signatures are
  -- sorted again everywhere.
  affected := coalesce(affected, '{}') || coalesce((
    select array_agg(distinct u.signature) from pg_temp.unsorted u
    where u.signature is not null
  ), '{}');
  drop table pg_temp.unsorted;
  perform private.recategorize_signatures(affected);
end;
$$;

-- Same contract: what follows what a bank gave.
create or replace function private.refresh_account_categories(
  p_account_id uuid
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.refresh_account_categories(p_account_id, true);
$$;

-- The contract of refresh_account_transactions(uuid); p_measure as in
-- refresh_account_categories.
create function private.refresh_account_transactions(
  p_account_id uuid,
  p_measure boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target uuid;
begin
  perform private.refresh_account_categories(p_account_id, p_measure);
  perform private.match_provisions(a.owner_space_id)
  from public.accounts a where a.id = p_account_id;
  for target in
    select m.space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id
    join public.space_members m on m.user_id = s.personal_owner_id
    join public.spaces shared on shared.id = m.space_id
      and shared.kind = 'shared'
    where a.id = p_account_id
    union
    select a.owner_space_id
    from public.accounts a
    join public.spaces s on s.id = a.owner_space_id and s.kind = 'shared'
    where a.id = p_account_id
  loop
    perform private.match_settlements(target);
    perform private.match_contributions(target);
  end loop;
end;
$$;

-- Same contract.
create or replace function private.refresh_account_transactions(
  p_account_id uuid
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.refresh_account_transactions(p_account_id, true);
$$;

-- ---------------------------------------------------------------------------
-- One writer of lines per account, and the bank for the bank only
-- ---------------------------------------------------------------------------

-- One file or one sync at a time brings lines to an account: a sync that ran
-- during a file would not see its lines and add them again. Kept until the
-- end of the transaction; to take before the lock of the bank.
create function private.lock_account_lines(p_account_id uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  select pg_advisory_xact_lock(
    hashtext('account_lines'), hashtext(p_account_id::text)
  );
$$;

-- Same contract, but the bank is left alone: a file writes in its account
-- only (see refresh_account_categories), so it does not make the syncs of the
-- other users of the bank wait. Nothing is locked for who has no access.
create or replace function private.lock_import_account(p_account_id uuid)
returns public.accounts
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.import_account(p_account_id);
  perform private.lock_account_lines(p_account_id);
  perform 1 from public.accounts where id = p_account_id for update;
  return private.import_account(p_account_id);
end;
$$;

-- Same contract; a user keeps at most imported_lines_max() lines from files,
-- and the bank of the account is not measured again.
create or replace function public.import_lines(
  p_import_id uuid,
  p_account_id uuid,
  p_lines jsonb,
  p_balance_cents bigint default null
)
returns integer
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  target public.accounts;
  moment timestamptz := clock_timestamp();
  counted date;
  first_line date;
  last_line date;
  balance_time timestamptz;
  added integer;
  moved bigint;
begin
  target := private.lock_import_account(p_account_id);
  -- The answer got lost, and the app asks again.
  select i.added_count into added
  from public.account_imports i
  where i.id = p_import_id and i.account_id = p_account_id;
  if found then
    return added;
  end if;
  perform private.check_import_lines(p_lines);
  counted := private.counted_until(target);

  create temporary table chosen on commit drop as
  select l.line, l.booked_at, l.amount_cents,
    left(btrim(l.raw_label), 500) as raw_label,
    nullif(left(btrim(l.counterparty), 200), '') as counterparty
  from jsonb_to_recordset(p_lines) as l (
    line integer, booked_at date, amount_cents bigint, raw_label text,
    counterparty text, choice text
  )
  left join private.pair_lines(p_account_id, p_lines) known on known.line = l.line
  where l.choice = 'add' or (l.choice = 'new' and known.line is null);

  select count(*), coalesce(sum(c.amount_cents) filter (
    where c.booked_at > counted), 0)
  into added, moved
  from pg_temp.chosen c;
  if added = 0 then
    drop table pg_temp.chosen;
    return 0;
  end if;
  -- Undoing an import, or deleting its account, gives the room back.
  if added + coalesce((
    select sum(i.added_count) from public.account_imports i
    where i.imported_by = (select auth.uid())
  ), 0) > private.imported_lines_max() then
    raise exception 'too many lines from files' using errcode = '22023';
  end if;

  select min(l.booked_at), max(l.booked_at) into first_line, last_line
  from jsonb_to_recordset(p_lines) as l (booked_at date);
  if moved <> 0 or p_balance_cents is not null then
    -- The middle of the last day, which is that day on every phone; greatest
    -- leaves out a balance that has no time.
    balance_time := greatest(
      target.balance_at,
      least(moment, (last_line + time '12:00') at time zone 'UTC')
    );
  end if;
  insert into public.account_imports (
    id, account_id, imported_by, created_at, first_on, last_on, added_count,
    counted_until, balance_at, old_balance_cents, old_expected_balance_cents,
    old_balance_at
  )
  values (
    p_import_id, p_account_id, (select auth.uid()), moment, first_line,
    last_line, added,
    -- A balance that is given counts every line of the file.
    case when p_balance_cents is null then counted
      else greatest(counted, last_line) end,
    balance_time, target.balance_cents, target.expected_balance_cents,
    target.balance_at
  );

  insert into public.transactions (
    account_id, fingerprint, booked_at, amount_cents, currency, raw_label,
    counterparty, status, signature, import_id
  )
  select p_account_id, 'import:' || p_import_id || ':' || c.line, c.booked_at,
    c.amount_cents, target.currency, c.raw_label, c.counterparty, 'booked',
    -- Read again with the words of the bank, when there is one.
    case when length(s.signature) >= 3 then s.signature end,
    p_import_id
  from pg_temp.chosen c
  cross join lateral (
    select coalesce(
      nullif(public.normalize_label(c.counterparty), ''),
      public.normalize_label(c.raw_label)
    ) as signature
  ) s;
  drop table pg_temp.chosen;

  if balance_time is not null then
    update public.accounts
    set balance_cents = coalesce(p_balance_cents, balance_cents + moved),
        expected_balance_cents = case
          when p_balance_cents is null then expected_balance_cents + moved end,
        -- The balance comes from this import: see private.counted_until.
        balance_at = balance_time
    where id = p_account_id;
  end if;

  perform private.refresh_account_transactions(p_account_id, false);
  return added;
end;
$$;

-- Same contract; the bank of the account is not measured again.
create or replace function public.undo_import(p_import_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
set statement_timeout = '60s'
as $$
declare
  undone public.account_imports;
  target public.accounts;
begin
  select * into undone from public.account_imports where id = p_import_id;
  if not found then
    raise exception 'import not found' using errcode = '42501';
  end if;
  target := private.lock_import_account(undone.account_id);
  if exists (
    select 1 from public.account_imports i
    where i.account_id = undone.account_id
      and i.created_at > undone.created_at
  ) then
    raise exception 'only the last import can be undone' using errcode = '22023';
  end if;

  -- The other sides of the transfers it had brought are sorted again.
  delete from public.transaction_splits s
  using public.transactions t, public.transactions other
  where other.import_id = undone.id
    and t.transfer_pair_id = other.id
    and s.transaction_id = t.id
    and s.source = 'auto';
  delete from public.transactions t where t.import_id = undone.id;

  if target.balance_at = undone.balance_at then
    update public.accounts
    set balance_cents = undone.old_balance_cents,
        expected_balance_cents = undone.old_expected_balance_cents,
        balance_at = undone.old_balance_at
    where id = target.id;
  end if;
  delete from public.account_imports where id = undone.id;

  perform private.refresh_account_transactions(target.id, false);
end;
$$;

-- Same contract; waits for a file that is being imported into the account
-- before it takes the lock of the bank, never the other way round.
create or replace function public.bank_ingest_transactions(
  p_account_id uuid,
  p_since date,
  p_transactions jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted integer;
begin
  perform private.lock_account_lines(p_account_id);
  perform private.lock_bank(p_account_id);

  delete from public.transactions t
  where t.account_id = p_account_id
    and t.status = 'pending'
    and (p_since is null or t.booked_at >= p_since);

  create temporary table incoming on commit drop as
  select row_number() over ()::integer as line, x.*
  from jsonb_to_recordset(p_transactions) as x (
    provider_tx_id text,
    fingerprint text,
    booked_at date,
    value_at date,
    amount_cents bigint,
    currency text,
    raw_label text,
    counterparty text,
    status public.transaction_status,
    merchant_category_code text,
    bank_transaction_code text,
    proprietary_code text,
    remittance_lines text[]
  );

  update public.transactions t
  set merchant_category_code = coalesce(
        t.merchant_category_code, i.merchant_category_code),
      bank_transaction_code = coalesce(
        t.bank_transaction_code, i.bank_transaction_code),
      proprietary_code = coalesce(t.proprietary_code, i.proprietary_code),
      remittance_lines = coalesce(t.remittance_lines, i.remittance_lines)
  from pg_temp.incoming i
  where t.account_id = p_account_id
    and (
      (i.provider_tx_id is not null and t.provider_tx_id = i.provider_tx_id)
      or t.fingerprint = i.fingerprint
    )
    and (
      (t.merchant_category_code is null and i.merchant_category_code is not null)
      or (t.bank_transaction_code is null and i.bank_transaction_code is not null)
      or (t.proprietary_code is null and i.proprietary_code is not null)
      or (t.remittance_lines is null and i.remittance_lines is not null)
    );

  if exists (
    select 1 from public.transactions t
    where t.account_id = p_account_id and t.import_id is not null
  ) then
    perform private.adopt_imported(p_account_id);
  end if;

  insert into public.transactions (
    account_id, provider_tx_id, fingerprint, booked_at, value_at,
    amount_cents, currency, raw_label, counterparty, status,
    merchant_category_code, bank_transaction_code, proprietary_code,
    remittance_lines
  )
  select p_account_id, i.provider_tx_id, i.fingerprint, i.booked_at,
    i.value_at, i.amount_cents, i.currency, coalesce(i.raw_label, ''),
    i.counterparty, i.status, i.merchant_category_code,
    i.bank_transaction_code, i.proprietary_code, i.remittance_lines
  from pg_temp.incoming i
  on conflict do nothing;

  get diagnostics inserted = row_count;
  drop table pg_temp.incoming;

  perform private.refresh_account_transactions(p_account_id);
  return inserted;
end;
$$;

-- ---------------------------------------------------------------------------
-- Accounts kept by hand
-- ---------------------------------------------------------------------------

-- Same contract; a space holds at most manual_accounts_max() of them.
create or replace function public.create_manual_account(
  p_space_id uuid,
  p_name text,
  p_kind public.account_kind,
  p_balance_cents bigint,
  p_currency text default 'EUR',
  p_institution_name text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_id uuid;
begin
  if not public.is_space_member(p_space_id) then
    raise exception 'not a member of this space' using errcode = '42501';
  end if;
  if (
    select count(*) from public.accounts a
    where a.owner_space_id = p_space_id and a.connection_id is null
  ) >= private.manual_accounts_max() then
    raise exception 'too many accounts kept by hand' using errcode = '22023';
  end if;

  insert into public.accounts (
    owner_space_id, kind, name, institution_name, currency, balance_cents,
    balance_at
  )
  values (
    p_space_id, p_kind, btrim(p_name), nullif(btrim(p_institution_name), ''),
    p_currency, p_balance_cents, now()
  )
  returning id into new_id;

  return new_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

revoke execute on function
  private.devices_max(),
  private.imported_lines_max(),
  private.manual_accounts_max(),
  private.clean_name(text),
  private.can_read_transaction_as(uuid, uuid),
  private.signatures_in(text, uuid),
  private.refresh_account_categories(uuid, boolean),
  private.refresh_account_transactions(uuid, boolean),
  private.lock_account_lines(uuid)
from public, anon, authenticated;

revoke execute on function public.release_notifications(uuid[])
from public, anon, authenticated;
grant execute on function public.release_notifications(uuid[])
to service_role;

-- ---------------------------------------------------------------------------
-- Backfill
-- ---------------------------------------------------------------------------

-- The banks whose words were measured with lines from files.
select private.recategorize_signatures(private.refresh_signatures(c.name))
from (
  select distinct c.institution_name as name
  from public.bank_connections c
  join public.accounts a on a.connection_id = c.id
  where exists (
    select 1 from public.transactions t
    where t.account_id = a.id and t.import_id is not null
  )
) c;
