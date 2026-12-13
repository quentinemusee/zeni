-- The shared default keeps its category on a tie.
--
-- The first correction of a signature sets the shared default; another
-- category replaces it only with more votes. On a tie, the category that
-- reached that number of votes first (its latest vote is the oldest) keeps
-- the default, instead of the category voted first ever.

create or replace function private.shared_category(
  p_space_id uuid,
  p_signature text
)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  with votes as (
    select distinct on (s.space_id) s.space_id, c.name_key, s.created_at
    from public.transactions t
    join public.transaction_splits s on s.transaction_id = t.id
    join public.categories c on c.id = s.category_id
    where t.signature = p_signature
      and t.mirror_of is null
      and t.transfer_pair_id is null
      and s.source = 'manual'
      and c.name_key is not null
      and c.system_kind is distinct from 'transfer'
      and c.system_kind is distinct from 'uncategorized'
      and not exists (
        select 1 from public.transaction_splits o
        where o.transaction_id = t.id and o.id <> s.id
      )
    order by s.space_id, s.created_at desc, s.id desc
  ),
  winner as (
    select v.name_key
    from votes v
    group by v.name_key
    order by count(*) desc, max(v.created_at), v.name_key
    limit 1
  )
  select c.id
  from winner w
  join public.categories c
    on c.name_key = w.name_key and c.space_id = p_space_id
  where p_signature is not null
    and not c.hidden
    and (
      select count(distinct a.owner_space_id)
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where t.signature = p_signature and t.mirror_of is null
    ) >= private.shared_min_spaces();
$$;

-- Sort again the signatures someone corrected.
select private.recategorize_signatures(coalesce(array_agg(distinct t.signature), '{}'))
from public.transactions t
join public.transaction_splits s on s.transaction_id = t.id
where s.source = 'manual' and t.signature is not null;
