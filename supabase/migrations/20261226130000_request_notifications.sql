-- Milestone 8, changes in shared spaces: who is asked, who is told.
--
-- * `change_request` goes to every member a pending request waits for. It
--   follows the request: written when someone starts to be waited for (a new
--   request, a new member, a member who stops trusting all), removed while
--   unread when they no longer are (they answered, or the request was
--   refused, cancelled or applied).
-- * `change_applied` goes to the members a change did without: they neither
--   asked nor answered, because they trust all. A reverted change removes it
--   while unread.
-- * Neither the author nor who decided is told what they did.
-- * Both are pushed at once, not at the next sync.

-- The members the pending requests of a space wait for: the others than the
-- author who neither trust all nor answered (see `settle_request`).
create function private.awaited_answers(p_space_id uuid)
returns table (request_id uuid, user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, m.user_id
  from public.space_requests r
  join public.space_members m on m.space_id = r.space_id
  where r.space_id = p_space_id
    and r.status = 'pending'
    and m.user_id is distinct from r.created_by
    and not m.trust_all
    and not exists (
      select 1 from public.space_request_votes v
      where v.request_id = r.id and v.user_id = m.user_id
    );
$$;

-- What a notification says of a request; author_name is null when unknown.
create function private.request_payload(p_request public.space_requests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'request_id', (p_request).id,
    'request_kind', (p_request).kind,
    'author_name', (
      select nullif(btrim(p.display_name), '') from public.profiles p
      where p.id = (p_request).created_by
    )
  );
$$;

-- Makes the unread `change_request` notifications of a space those of the
-- members its requests wait for.
create function private.refresh_request_notifications(p_space_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.notifications n
  where n.space_id = p_space_id
    and n.kind = 'change_request'
    and n.read_at is null
    and not exists (
      select 1 from private.awaited_answers(p_space_id) a
      where a.request_id = n.request_id and a.user_id = n.user_id
    );

  insert into public.notifications (user_id, space_id, kind, payload)
  select a.user_id, p_space_id, 'change_request', private.request_payload(r)
  from private.awaited_answers(p_space_id) a
  join public.space_requests r on r.id = a.request_id
  join public.notification_settings s
    on s.user_id = a.user_id and s.change_requests
  on conflict do nothing;
end;
$$;

create function private.on_request_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_request_notifications(new.space_id);
  if new.status = 'applied' then
    insert into public.notifications (user_id, space_id, kind, payload)
    select m.user_id, new.space_id, 'change_applied',
      private.request_payload(new)
    from public.space_members m
    join public.notification_settings s
      on s.user_id = m.user_id and s.applied_changes
    where m.space_id = new.space_id
      and m.user_id is distinct from new.created_by
      and m.user_id is distinct from new.decided_by
      and not exists (
        select 1 from public.space_request_votes v
        where v.request_id = new.id and v.user_id = m.user_id
      )
    on conflict do nothing;
  elsif new.status = 'reverted' then
    delete from public.notifications
    where request_id = new.id and read_at is null;
  end if;
  return null;
end;
$$;

create trigger space_requests_notify
after insert or update of status on public.space_requests
for each row execute function private.on_request_changed();

create function private.on_request_answered()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_request_notifications(r.space_id)
  from public.space_requests r where r.id = new.request_id;
  return null;
end;
$$;

create trigger space_request_votes_notify
after insert or update on public.space_request_votes
for each row execute function private.on_request_answered();

create function private.on_member_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.refresh_request_notifications(new.space_id);
  return null;
end;
$$;

create trigger space_members_notify
after insert or update of trust_all on public.space_members
for each row execute function private.on_member_changed();

-- ---------------------------------------------------------------------------
-- Pushed at once
-- ---------------------------------------------------------------------------

create function private.push_request_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from inserted
    where kind in ('change_request', 'change_applied')
  ) then
    perform private.request_push();
  end if;
  return null;
end;
$$;

create trigger notifications_push_requests
after insert on public.notifications
referencing new table as inserted
for each statement execute function private.push_request_notifications();

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke execute on function
  private.awaited_answers(uuid),
  private.request_payload(public.space_requests),
  private.refresh_request_notifications(uuid),
  private.on_request_changed(),
  private.on_request_answered(),
  private.on_member_changed(),
  private.push_request_notifications()
from public, anon, authenticated;
