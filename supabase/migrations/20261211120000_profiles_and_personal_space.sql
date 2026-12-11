-- Milestone 1: user profiles, spaces and memberships.
--
-- Every user owns exactly one personal space (a space with a single member),
-- created together with the profile when the auth user is inserted.
-- Shared spaces arrive in milestone 6; their columns already exist here.
--
-- Security model: RLS is enabled on every table. Clients may only read rows
-- they are entitled to and may only update the editable columns of their own
-- profile. Every other write goes through SECURITY DEFINER functions.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

create type public.space_kind as enum ('personal', 'shared');

create type public.space_role as enum ('owner', 'member');

create type public.shared_expense_mode as enum (
  'common_balanced',
  'common_unbalanced',
  'ignore'
);

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '',
  avatar_url text,
  -- null means "follow the device language".
  locale text check (locale in ('fr', 'en')),
  monthly_income_cents bigint check (monthly_income_cents >= 0),
  income_visible boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is
  'One row per auth user, created by the on_auth_user_created trigger.';

create table public.spaces (
  id uuid primary key default gen_random_uuid(),
  kind public.space_kind not null,
  -- Personal spaces have no stored name: the app shows a translated label.
  name text,
  -- Set only for personal spaces: guarantees one personal space per user and
  -- deletes it with the user.
  personal_owner_id uuid unique references auth.users (id) on delete cascade,
  budget_month_start_day smallint not null default 1
    check (budget_month_start_day between 1 and 31),
  shared_expense_mode public.shared_expense_mode not null
    default 'common_balanced',
  -- Derived from member agreements (milestone 6); never set directly.
  combined_view boolean not null default false,
  created_at timestamptz not null default now(),
  constraint spaces_personal_shape check (
    (kind = 'personal' and personal_owner_id is not null and name is null)
    or (
      kind = 'shared'
      and personal_owner_id is null
      and name is not null
      and length(btrim(name)) > 0
    )
  )
);

create table public.space_members (
  space_id uuid not null references public.spaces (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role public.space_role not null default 'member',
  -- "Global authorization": changes proposed by others apply immediately.
  trust_all boolean not null default false,
  joined_at timestamptz not null default now(),
  primary key (space_id, user_id)
);

create index space_members_user_id_idx on public.space_members (user_id);

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- SECURITY DEFINER so that policies on space_members can call it without
-- recursing into their own RLS.
create function public.is_space_member(target_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.space_members m
    where m.space_id = target_space_id
      and m.user_id = (select auth.uid())
  );
$$;

revoke execute on function public.is_space_member(uuid) from public, anon;
grant execute on function public.is_space_member(uuid) to authenticated;

create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Sign-up: profile + personal space + owner membership
-- ---------------------------------------------------------------------------

create function public.handle_new_user()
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
    coalesce(
      nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''),
      nullif(btrim(new.raw_user_meta_data ->> 'name'), ''),
      split_part(coalesce(new.email, ''), '@', 1)
    ),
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

revoke execute on function public.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Privileges (defense in depth on top of RLS)
-- ---------------------------------------------------------------------------

revoke all on public.profiles, public.spaces, public.space_members from anon;
revoke all on public.profiles, public.spaces, public.space_members
  from authenticated;

grant select on public.profiles, public.spaces, public.space_members
  to authenticated;
grant update (display_name, avatar_url, locale, monthly_income_cents,
  income_visible) on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.spaces enable row level security;
alter table public.space_members enable row level security;

-- Profiles: only your own for now. Fellow members will read a restricted
-- view (income hidden unless income_visible) in milestone 6.
create policy profiles_select_own on public.profiles
for select to authenticated
using (id = (select auth.uid()));

create policy profiles_update_own on public.profiles
for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

create policy spaces_select_member on public.spaces
for select to authenticated
using (public.is_space_member(id));

create policy space_members_select_member on public.space_members
for select to authenticated
using (public.is_space_member(space_id));
