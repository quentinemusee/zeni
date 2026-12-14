-- Merchant signatures without reference lines.
--
-- Banks split a label into remittance lines. Some line positions carry a
-- reference that changes with every transaction, so the same merchant got
-- one signature per transaction. Measured per bank: among the transactions
-- whose label has N lines, the line at position P is a reference when at
-- least reference_min_percent() of them carry a value (normalized) that no
-- other transaction has there, over at least reference_min_transactions()
-- transactions. Such lines leave the signature; when nothing but bank words
-- remains, the signature of the whole label is kept. Transactions without
-- stored lines keep the signature of their whole label.

-- ---------------------------------------------------------------------------
-- Measured reference lines
-- ---------------------------------------------------------------------------

create table private.label_reference_lines (
  institution_name text not null,
  line_count integer not null,
  position integer not null,
  primary key (institution_name, line_count, position)
);

alter table private.label_reference_lines enable row level security;

-- A line position is measured over at least this many transactions.
create function private.reference_min_transactions()
returns integer
language sql
immutable
set search_path = ''
as $$ select 10 $$;

-- A line position whose value is unique in at least this share (in percent)
-- of its transactions is a reference.
create function private.reference_min_percent()
returns integer
language sql
immutable
set search_path = ''
as $$ select 50 $$;

-- Measures the reference lines of a bank again (mirrors and internal
-- transfers left out, as for the context words).
create function private.refresh_label_reference_lines(p_institution text)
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

-- ---------------------------------------------------------------------------
-- Signatures
-- ---------------------------------------------------------------------------

-- Same contract: the counterparty when the bank gives one; else the label
-- without its reference lines, without the bank's words and without
-- context at its end; else the same from the whole label.
create or replace function private.bank_signatures(p_institution text)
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

-- Same contract; also measures the reference lines, and moves the
-- provisions that followed a signature which became another one.
create or replace function private.refresh_signatures(p_institution text)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  changed text[];
begin
  perform private.refresh_label_noise(p_institution);
  perform private.refresh_label_context(p_institution);
  perform private.refresh_label_reference_lines(p_institution);

  create temporary table signature_changes on commit drop as
  select t.id, t.signature as old_signature, x.signature as new_signature
  from private.bank_signatures(p_institution) x
  join public.transactions t on t.id = x.transaction_id
  where t.signature is distinct from x.signature;

  update public.transactions t
  set signature = c.new_signature
  from pg_temp.signature_changes c
  where t.id = c.id;

  -- A provision follows its signature when all of its transactions moved
  -- to the same new one and no transaction keeps the old one.
  update public.provisions p
  set signature = m.new_signature
  from (
    select c.old_signature, min(c.new_signature) as new_signature
    from pg_temp.signature_changes c
    where c.old_signature is not null
    group by c.old_signature
    having count(distinct c.new_signature) = 1
      and count(c.new_signature) = count(*)
  ) m
  where p.signature = m.old_signature
    and not exists (
      select 1 from public.transactions t where t.signature = m.old_signature
    );

  select coalesce(array_agg(distinct s) filter (where s is not null), '{}')
  into changed
  from pg_temp.signature_changes c
  cross join lateral (values (c.old_signature), (c.new_signature)) v (s);

  drop table pg_temp.signature_changes;
  return changed;
end;
$$;

revoke execute on function
  private.reference_min_transactions(),
  private.reference_min_percent(),
  private.refresh_label_reference_lines(text)
from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Backfill
-- ---------------------------------------------------------------------------

select private.recategorize_signatures(private.refresh_signatures(c.name))
from (select distinct institution_name as name from public.bank_connections) c;
