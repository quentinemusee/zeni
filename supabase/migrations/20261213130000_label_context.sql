-- Context words at the end of signatures (milestone 3).
--
-- Banks append context to the merchant name: a city, a country, the account
-- holder's name, a month... The same merchant then gets one signature per
-- city, and banks that leave the city out never match the others.
--
-- A context word is measured, per bank, from the signatures themselves: it
-- never starts a signature (merchant names do) and it follows at least
-- `context_min_heads()` different first words (a city follows many
-- merchants). Such words are dropped from the end of signatures; a word in
-- the middle stays, so that two merchants never merge into one.

-- ---------------------------------------------------------------------------
-- Measured context words
-- ---------------------------------------------------------------------------

create table private.label_context (
  institution_name text not null,
  token text not null,
  primary key (institution_name, token)
);

alter table private.label_context enable row level security;

-- A word must follow this many different first words to be context.
create function private.context_min_heads()
returns integer
language sql
immutable
set search_path = ''
as $$ select 4 $$;

-- A normalized label without the words of its bank (see label_noise).
create function private.label_without_noise(
  p_institution text,
  p_normalized_label text
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select string_agg(w.token, ' ' order by w.position)
  from unnest(string_to_array(p_normalized_label, ' '))
    with ordinality as w (token, position)
  where w.token <> ''
    and not exists (
      select 1 from private.label_noise n
      where n.institution_name = p_institution and n.token = w.token
    );
$$;

-- [p_text] without the context words of its bank at its end; its first word
-- always stays.
create function private.without_trailing_context(
  p_institution text,
  p_text text
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  with words as (
    select w.token, w.position
    from unnest(string_to_array(p_text, ' ')) with ordinality as w (token, position)
  ),
  kept as (
    select greatest(coalesce(max(w.position), 0), 1) as last_position
    from words w
    where not exists (
      select 1 from private.label_context c
      where c.institution_name = p_institution and c.token = w.token
    )
  )
  select string_agg(w.token, ' ' order by w.position)
  from words w, kept k
  where w.position <= k.last_position;
$$;

-- Measures the context words of a bank again, from its labels without its
-- noise words (mirrors and internal transfers left out).
create function private.refresh_label_context(p_institution text)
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

-- ---------------------------------------------------------------------------
-- Signatures without trailing context
-- ---------------------------------------------------------------------------

-- Same contract: the counterparty when the bank gives one, else the label
-- without the bank's words and without context at its end.
create or replace function private.transaction_signature(
  p_institution text,
  p_normalized_label text,
  p_counterparty text
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when length(s.signature) >= 3 then s.signature end
  from (
    select coalesce(
      nullif(public.normalize_label(p_counterparty), ''),
      private.without_trailing_context(
        p_institution,
        private.label_without_noise(p_institution, p_normalized_label)
      )
    ) as signature
  ) s;
$$;

-- Same contract; also measures the bank's context words.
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

  with computed as (
    select t.id, t.signature as old_signature,
      private.transaction_signature(
        p_institution, t.normalized_label, t.counterparty
      ) as new_signature
    from public.transactions t
    join public.accounts a on a.id = t.account_id
    join public.bank_connections c on c.id = a.connection_id
    where c.institution_name = p_institution
  ),
  updated as (
    update public.transactions t
    set signature = x.new_signature
    from computed x
    where t.id = x.id
      and x.old_signature is distinct from x.new_signature
    returning x.old_signature, x.new_signature
  )
  select coalesce(array_agg(distinct s) filter (where s is not null), '{}')
  into changed
  from updated u
  cross join lateral (values (u.old_signature), (u.new_signature)) v (s);

  return changed;
end;
$$;

revoke execute on function
  private.context_min_heads(),
  private.label_without_noise(text, text),
  private.without_trailing_context(text, text),
  private.refresh_label_context(text)
from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Backfill
-- ---------------------------------------------------------------------------

select private.recategorize_signatures(private.refresh_signatures(c.name))
from (select distinct institution_name as name from public.bank_connections) c;
