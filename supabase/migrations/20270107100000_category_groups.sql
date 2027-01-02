-- Categories by group: a colour for each group of the default list, many more
-- default categories, and a category that moves from a group to another.
--
-- * The default top-level categories get a colour, and their subcategories
--   take it: a group reads at a glance. Only the default categories that had
--   no colour change; what a member coloured stays.
-- * When the colour of a group changes, its subcategories that had the same
--   one follow.
-- * The default list grows: four groups (children, pets, personal care,
--   work) and more subcategories. Every space gets the new ones; none is
--   removed, renamed or reordered.
-- * move_category makes a category a subcategory of another, or a group.
--
-- Security: nothing new is readable; the new RPC is SECURITY DEFINER, checks
-- the membership like the others, and anon gets nothing.

-- ---------------------------------------------------------------------------
-- The colours of the groups
-- ---------------------------------------------------------------------------

alter table private.default_categories
  add column color text check (color is null or color ~ '^#[0-9A-F]{6}$');

update private.default_categories d
set color = c.color
from (values
  ('housing', '#1E88E5'),
  ('food', '#FB8C00'),
  ('transport', '#5E35B1'),
  ('health', '#E53935'),
  ('leisure', '#D81B60'),
  ('shopping', '#8E24AA'),
  ('finance', '#00897B'),
  ('education', '#3949AB'),
  ('cash', '#6D4C41'),
  ('other', '#757575'),
  ('children', '#00ACC1'),
  ('pets', '#7CB342'),
  ('personal_care', '#FFB300'),
  ('work', '#546E7A')
) as c (key, color)
where d.key = c.key;

-- 'other' closes the list of a new space, after the new groups.
update private.default_categories set position = 30 where key = 'other';

-- ---------------------------------------------------------------------------
-- The richer default list
-- ---------------------------------------------------------------------------

insert into private.default_categories
  (key, parent_key, icon, position, system_kind)
values
  ('children', null, 'child_care', 20, null),
  ('pets', null, 'pets', 21, null),
  ('personal_care', null, 'spa', 22, null),
  ('work', null, 'work', 23, null);

update private.default_categories d
set color = c.color
from (values
  ('housing', '#1E88E5'),
  ('food', '#FB8C00'),
  ('transport', '#5E35B1'),
  ('health', '#E53935'),
  ('leisure', '#D81B60'),
  ('shopping', '#8E24AA'),
  ('finance', '#00897B'),
  ('education', '#3949AB'),
  ('cash', '#6D4C41'),
  ('other', '#757575'),
  ('children', '#00ACC1'),
  ('pets', '#7CB342'),
  ('personal_care', '#FFB300'),
  ('work', '#546E7A')
) as c (key, color)
where d.key = c.key and d.color is null;

insert into private.default_categories
  (key, parent_key, icon, position, system_kind)
values
  ('condo_fees', 'housing', 'apartment', 7, null),
  ('home_works', 'housing', 'construction', 8, null),
  ('household_help', 'housing', 'cleaning_services', 9, null),
  ('garden', 'housing', 'yard', 10, null),
  ('moving', 'housing', 'local_shipping', 11, null),
  ('bakery', 'food', 'bakery_dining', 2, null),
  ('fast_food', 'food', 'fastfood', 3, null),
  ('coffee_bars', 'food', 'local_cafe', 4, null),
  ('meal_delivery', 'food', 'delivery_dining', 5, null),
  ('taxi', 'transport', 'local_taxi', 6, null),
  ('vehicle_rental', 'transport', 'car_rental', 7, null),
  ('bike', 'transport', 'pedal_bike', 8, null),
  ('dentist', 'health', 'sentiment_very_satisfied', 3, null),
  ('optician', 'health', 'visibility', 4, null),
  ('hospital', 'health', 'emergency', 5, null),
  ('hobbies', 'leisure', 'palette', 5, null),
  ('video_games', 'leisure', 'videogame_asset', 6, null),
  ('betting', 'leisure', 'casino', 7, null),
  ('hotels', 'leisure', 'hotel', 8, null),
  ('books_press', 'leisure', 'newspaper', 9, null),
  ('music_movies', 'leisure', 'movie', 10, null),
  ('tobacco', 'shopping', 'smoking_rooms', 4, null),
  ('jewelry', 'shopping', 'diamond', 5, null),
  ('diy', 'shopping', 'hardware', 6, null),
  ('flowers', 'shopping', 'local_florist', 7, null),
  ('income_tax', 'finance', 'assured_workload', 4, null),
  ('property_tax', 'finance', 'domain', 5, null),
  ('fines', 'finance', 'report', 6, null),
  ('donations', 'finance', 'volunteer_activism', 7, null),
  ('alimony', 'finance', 'family_restroom', 8, null),
  ('legal_fees', 'finance', 'balance', 9, null),
  ('tuition', 'education', 'history_edu', 0, null),
  ('school_supplies', 'education', 'backpack', 1, null),
  ('training', 'education', 'cast_for_education', 2, null),
  ('childcare', 'children', 'child_friendly', 0, null),
  ('school_meals', 'children', 'lunch_dining', 1, null),
  ('children_activities', 'children', 'sports_soccer', 2, null),
  ('toys', 'children', 'toys', 3, null),
  ('baby_supplies', 'children', 'stroller', 4, null),
  ('pocket_money', 'children', 'paid', 5, null),
  ('pet_food', 'pets', 'cruelty_free', 0, null),
  ('vet', 'pets', 'healing', 1, null),
  ('hairdresser', 'personal_care', 'content_cut', 0, null),
  ('cosmetics', 'personal_care', 'brush', 1, null),
  ('wellness', 'personal_care', 'self_improvement', 2, null),
  ('business_travel', 'work', 'luggage', 0, null),
  ('work_meals', 'work', 'ramen_dining', 1, null),
  ('office_supplies', 'work', 'print', 2, null),
  ('professional_fees', 'work', 'badge', 3, null),
  ('administrative', 'other', 'description', 0, null),
  ('postal', 'other', 'local_post_office', 1, null);

-- A subcategory takes the colour its group has in the space.
create or replace function private.seed_categories(p_space_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.categories
    (space_id, name_key, icon, color, position, system_kind)
  select p_space_id, d.key, d.icon, d.color, d.position, d.system_kind
  from private.default_categories d
  where d.parent_key is null
  on conflict do nothing;

  insert into public.categories
    (space_id, parent_id, name_key, icon, color, position)
  select p_space_id, p.id, d.key, d.icon, p.color, d.position
  from private.default_categories d
  join public.categories p
    on p.space_id = p_space_id and p.name_key = d.parent_key
  where d.parent_key is not null
  on conflict do nothing;
$$;

-- The spaces that exist: the groups first, so that the new subcategories
-- find their colour.
update public.categories c
set color = d.color
from private.default_categories d
where c.name_key = d.key
  and c.parent_id is null
  and c.color is null
  and d.color is not null;

update public.categories c
set color = p.color
from public.categories p
where c.parent_id = p.id
  and c.name_key is not null
  and c.color is null
  and p.color is not null;

select private.seed_categories(id) from public.spaces;

-- ---------------------------------------------------------------------------
-- Client RPCs
-- ---------------------------------------------------------------------------

-- Renames (a null name keeps the translated default name) and changes the
-- icon and color. System categories cannot change. The subcategories that
-- had the colour of their group follow it.
create or replace function public.update_category(
  p_category_id uuid,
  p_name text,
  p_icon text,
  p_color text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  category public.categories := private.member_category(p_category_id);
begin
  if category.system_kind is not null then
    raise exception 'system categories cannot change' using errcode = '42501';
  end if;
  update public.categories
  set name = nullif(btrim(p_name), ''),
      icon = p_icon,
      color = upper(p_color)
  where id = p_category_id;
  if category.parent_id is null then
    update public.categories
    set color = upper(p_color)
    where parent_id = p_category_id
      and color is not distinct from category.color;
  end if;
end;
$$;

-- Makes a category a subcategory of p_parent_id, or a group when it is
-- null; it comes last there. Two levels only: a group that has subcategories
-- cannot become one.
create function public.move_category(
  p_category_id uuid,
  p_parent_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  category public.categories := private.member_category(p_category_id);
begin
  if category.system_kind is not null then
    raise exception 'system categories cannot change' using errcode = '42501';
  end if;
  if p_parent_id is not distinct from category.parent_id then
    return;
  end if;
  if p_parent_id is not null and (
    p_parent_id = p_category_id
    or exists (
      select 1 from public.categories c where c.parent_id = p_category_id
    )
  ) then
    raise exception 'a category that has subcategories cannot become one'
      using errcode = '23514';
  end if;
  -- categories_check_parent refuses a parent of another space, a system one
  -- and a subcategory.
  update public.categories
  set parent_id = p_parent_id,
      position = coalesce((
        select max(c.position) + 1 from public.categories c
        where c.space_id = category.space_id
          and c.parent_id is not distinct from p_parent_id
      ), 0)
  where id = p_category_id;
end;
$$;

revoke execute on function public.move_category(uuid, uuid)
from public, anon;

grant execute on function public.move_category(uuid, uuid)
to authenticated;
