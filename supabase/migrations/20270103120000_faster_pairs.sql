-- Pairing the lines of a file with the transactions of an account, without
-- looking at every pair.
--
-- private.pair_lines compared each line with each transaction of the same
-- amount at most four days apart, then sorted all these pairs: a file of
-- 10,000 lines of the same amount took 100 million comparisons. The pairs it
-- keeps are the first ones in an order (see below) of which it took any that
-- shared no line and no transaction with an earlier one. They are found here
-- step by step instead, each line looking only at the first transaction still
-- free in a few sorted lists.

-- Same contract, same pairs. The best come first:
--   1. those whose labels look alike, before the others;
--   2. the closest days;
--   3. the first line, then the first transaction by day and id.
-- Labels look alike when the one of the transaction holds, as whole words, the
-- label of the line (more than two letters) or its counterparty, or when the
-- label of the line holds the signature of the transaction. The others only
-- pair within the days of the lines.
--
-- For a rank of 1 and 2, every line takes in turn the first free transaction
-- of its lists: those of the day before or after at that distance that hold
-- its label, its counterparty or that have a signature it holds; then, once
-- no look-alike is left, any of that day. A transaction taken stays taken, so
-- each list is read through once.
create or replace function private.pair_lines(
  p_account_id uuid,
  p_lines jsonb,
  p_from_files boolean default false
)
returns table (line integer, transaction_id uuid)
language plpgsql
security definer
set search_path = ''
-- The temporary tables have no statistics: a plan that expects few rows would
-- be quadratic again. The cost this gives to a plan must not compile it.
set enable_nestloop = off
set jit = off
as $$
#variable_conflict use_column
declare
  first_on date;
  last_on date;
  -- The transactions by day and id, and whether they are taken.
  ids uuid[];
  taken boolean[];
  -- The lists, one after the other: numbers of transactions. heads and ends
  -- say where each starts, past what is taken, and stops.
  entries integer[];
  heads integer[];
  ends integer[];
  paired boolean[];
  turn record;
  list integer;
  head integer;
  best integer;
begin
  create temporary table pairing_lines on commit drop as
  select dense_rank() over (order by l.line)::integer as n, l.line,
    l.booked_at, l.amount_cents, x.label,
    case when length(x.label) > 2 then x.label end as long_label,
    nullif(public.normalize_label(l.counterparty), '') as name
  from jsonb_to_recordset(p_lines) as l (
    line integer, booked_at date, amount_cents bigint, raw_label text,
    counterparty text
  )
  cross join lateral (
    select public.normalize_label(l.raw_label) as label
  ) x;
  select min(l.booked_at), max(l.booked_at) into first_on, last_on
  from pg_temp.pairing_lines l;

  create temporary table pairing_known on commit drop as
  select row_number() over (order by t.booked_at, t.id)::integer as n, t.id,
    t.booked_at, t.amount_cents, t.normalized_label as label,
    nullif(t.signature, '') as merchant
  from public.transactions t
  where t.account_id = p_account_id
    and (t.import_id is not null or not p_from_files)
    and (t.amount_cents, t.booked_at) in (
      select l.amount_cents, l.booked_at + d.days
      from pg_temp.pairing_lines l
      cross join generate_series(-4, 4) as d (days)
    );

  -- Which label holds which words, as whole words: every run of words that
  -- starts like some of them and is as long. `known` labels are those of the
  -- transactions, `line` labels those of the lines.
  create temporary table pairing_held on commit drop as
  with searched as (
    select 'known' as side, l.long_label as words
    from pg_temp.pairing_lines l where l.long_label is not null
    union
    select 'known', l.name from pg_temp.pairing_lines l where l.name is not null
    union
    select 'line', k.merchant
    from pg_temp.pairing_known k where k.merchant is not null
  ),
  shapes as (
    select distinct s.side, x.words[1] as first_word,
      cardinality(x.words) as size
    from searched s
    cross join lateral (select string_to_array(s.words, ' ') as words) x
  ),
  labels as (
    select 'known' as side, k.label from pg_temp.pairing_known k
    union
    select 'line', l.label from pg_temp.pairing_lines l
  ),
  positions as (
    select l.side, l.label, x.words, w.word, w.at::integer as at
    from labels l
    cross join lateral (select string_to_array(l.label, ' ') as words) x
    cross join lateral unnest(x.words) with ordinality as w (word, at)
  ),
  runs as (
    select distinct p.side, p.label,
      array_to_string(p.words[p.at : p.at + s.size - 1], ' ') as words
    from positions p
    join shapes s on s.side = p.side and s.first_word = p.word
    where p.at + s.size - 1 <= cardinality(p.words)
  )
  select r.side, r.label, r.words
  from runs r
  join searched s on s.side = r.side and s.words = r.words;

  -- What each line looks for, by rank. A list is named by what its
  -- transactions have in common: `holds` words in their label, `named` a
  -- signature, or `any`, an amount and a day alone.
  create temporary table pairing_wanted on commit drop as
  select l.n, x.kind = 'any' as unlike, abs(d.days) as gap, x.kind,
    l.amount_cents, l.booked_at + d.days as booked_at, x.words
  from pg_temp.pairing_lines l
  cross join generate_series(-4, 4) as d (days)
  join (
    select l.n, 'holds' as kind, l.long_label as words
    from pg_temp.pairing_lines l where l.long_label is not null
    union
    select l.n, 'holds', l.name
    from pg_temp.pairing_lines l where l.name is not null
    union
    select l.n, 'named', h.words
    from pg_temp.pairing_lines l
    join pg_temp.pairing_held h on h.side = 'line' and h.label = l.label
    union
    select l.n, 'any', '' from pg_temp.pairing_lines l
  ) x on x.n = l.n
  where x.kind <> 'any' or l.booked_at + d.days between first_on and last_on;

  create temporary table pairing_lists on commit drop as
  with members as (
    select 'holds' as kind, k.amount_cents, k.booked_at, h.words, k.n
    from pg_temp.pairing_known k
    join pg_temp.pairing_held h on h.side = 'known' and h.label = k.label
    union all
    select 'named', k.amount_cents, k.booked_at, k.merchant, k.n
    from pg_temp.pairing_known k where k.merchant is not null
    union all
    select 'any', k.amount_cents, k.booked_at, '', k.n
    from pg_temp.pairing_known k
  )
  select dense_rank() over (
      order by m.kind, m.amount_cents, m.booked_at, m.words
    )::integer as list,
    row_number() over (
      order by m.kind, m.amount_cents, m.booked_at, m.words, m.n
    )::integer as place,
    m.*
  from members m
  where (m.kind, m.amount_cents, m.booked_at, m.words) in (
    select w.kind, w.amount_cents, w.booked_at, w.words
    from pg_temp.pairing_wanted w
  );

  select array_agg(k.id order by k.n), array_agg(false)
  into ids, taken
  from pg_temp.pairing_known k;
  select array_agg(e.n order by e.place) into entries
  from pg_temp.pairing_lists e;
  select array_agg(e.first_place order by e.list),
    array_agg(e.last_place order by e.list)
  into heads, ends
  from (
    select x.list, min(x.place) as first_place, max(x.place) as last_place
    from pg_temp.pairing_lists x
    group by x.list
  ) e;
  select array_agg(false) into paired
  from generate_series(1, (select max(l.n) from pg_temp.pairing_lines l));

  for turn in
    select w.n, min(l.line) as line, array_agg(distinct e.list) as lists
    from pg_temp.pairing_wanted w
    join (
      select distinct x.list, x.kind, x.amount_cents, x.booked_at, x.words
      from pg_temp.pairing_lists x
    ) e on e.kind = w.kind and e.amount_cents = w.amount_cents
      and e.booked_at = w.booked_at and e.words = w.words
    join (
      select distinct x.n, x.line from pg_temp.pairing_lines x
    ) l on l.n = w.n
    group by w.unlike, w.gap, w.n
    order by w.unlike, w.gap, w.n
  loop
    continue when paired[turn.n];
    best := null;
    foreach list in array turn.lists loop
      head := heads[list];
      while head <= ends[list] and taken[entries[head]] loop
        head := head + 1;
      end loop;
      heads[list] := head;
      if head <= ends[list] and (best is null or entries[head] < best) then
        best := entries[head];
      end if;
    end loop;
    if best is not null then
      taken[best] := true;
      paired[turn.n] := true;
      line := turn.line;
      transaction_id := ids[best];
      return next;
    end if;
  end loop;

  drop table pg_temp.pairing_lists, pg_temp.pairing_wanted,
    pg_temp.pairing_held, pg_temp.pairing_known, pg_temp.pairing_lines;
end;
$$;
