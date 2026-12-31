-- A member cannot make the phone of another ring without end.
--
-- Each request, and each change made without asking, is pushed at once. Who
-- sent and cancelled many made the phone of the others ring as many times.
-- Past ten in an hour from the same author, the notifications of a member are
-- still written, and wait in the app like the others: they are not pushed.

-- How many pushes a member got from an author since `since`.
create table private.request_push_counts (
  user_id uuid not null references auth.users (id) on delete cascade,
  author_id uuid not null references auth.users (id) on delete cascade,
  since timestamptz not null default now(),
  pushes integer not null,
  primary key (user_id, author_id)
);

create index request_push_counts_author_id_idx
  on private.request_push_counts (author_id);

alter table private.request_push_counts enable row level security;
revoke all on private.request_push_counts from public, anon, authenticated;

-- Same contract; a notification past the limit counts as pushed already.
create or replace function private.push_request_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  most constant integer := 10;
  written record;
  sent integer;
  ring boolean := false;
begin
  -- In one order, so that two spaces that write at once do not wait for each
  -- other.
  for written in
    select n.id, n.user_id, r.created_by as author_id
    from inserted n
    left join public.space_requests r on r.id = n.request_id
    where n.kind in ('change_request', 'change_applied')
    order by n.user_id, r.created_by, n.created_at, n.id
  loop
    if written.author_id is not null then
      insert into private.request_push_counts as c (user_id, author_id, pushes)
      values (written.user_id, written.author_id, 1)
      on conflict (user_id, author_id) do update
      set pushes = case
            when c.since < now() - interval '1 hour' then 1
            else least(c.pushes, most) + 1
          end,
        since = case
            when c.since < now() - interval '1 hour' then now()
            else c.since
          end
      returning c.pushes into sent;
      if sent > most then
        update public.notifications set pushed_at = now()
        where id = written.id;
        continue;
      end if;
    end if;
    ring := true;
  end loop;
  if ring then
    perform private.request_push();
  end if;
  return null;
end;
$$;
