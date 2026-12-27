-- Monthly summary (V1.1): who is told that a month is over, when, and with
-- which figures.
begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

-- ---------------------------------------------------------------------------
-- Fixtures: Alice and Bob share "Home", whose months start on the 1st; those
-- of Alice start on the 25th, and nothing happens in Bob's own space.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
   '{"full_name": "Alice"}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
   '{"full_name": "Bob"}');

update public.spaces set budget_month_start_day = 25
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
insert into public.spaces (id, kind, name)
values ('50000000-0000-0000-0000-000000000001', 'shared', 'Home');
insert into public.space_members (space_id, user_id, role)
values
  ('50000000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', 'owner'),
  ('50000000-0000-0000-0000-000000000001',
   '22222222-2222-2222-2222-222222222222', 'member');

insert into public.accounts (id, owner_space_id, kind, name, currency)
select v.id::uuid, s.id, 'checking', v.name, v.currency
from (values
  ('a0000000-0000-0000-0000-000000000001', 'alice', 'EUR'),
  ('a0000000-0000-0000-0000-000000000002', 'joint', 'EUR'),
  ('a0000000-0000-0000-0000-000000000003', 'joint too', 'EUR'),
  ('a0000000-0000-0000-0000-000000000004', 'dollars', 'USD')
) as v (id, name, currency)
join public.spaces s on case
  when v.name = 'alice'
    then s.personal_owner_id = '11111111-1111-1111-1111-111111111111'
  else s.name = 'Home'
end;

create function pg_temp.bank(p_account text, p_lines jsonb)
returns void
language sql
as $$
  select public.bank_ingest_transactions(a.id, null, (
    select jsonb_agg(jsonb_build_object(
      'fingerprint', x.label, 'booked_at', x."on", 'amount_cents', x.cents,
      'currency', a.currency, 'raw_label', x.label, 'status', 'booked'))
    from jsonb_to_recordset(p_lines) as x (label text, "on" date, cents bigint)
  ))
  from public.accounts a where a.name = p_account;
$$;

select pg_temp.bank('alice', '[
  {"label": "BEFORE", "on": "2026-11-24", "cents": -700},
  {"label": "SALAIRE", "on": "2026-11-25", "cents": 245000},
  {"label": "DINNER", "on": "2026-12-10", "cents": -4000},
  {"label": "GIFTS", "on": "2026-12-24", "cents": -6000},
  {"label": "AFTER", "on": "2026-12-25", "cents": -900}]');
select pg_temp.bank('joint', '[
  {"label": "FOOD", "on": "2026-12-01", "cents": -12000},
  {"label": "POWER", "on": "2026-12-31", "cents": -3000},
  {"label": "NEXT", "on": "2027-01-01", "cents": -800}]');
select pg_temp.bank('dollars',
  '[{"label": "TRIP", "on": "2026-12-05", "cents": -5500}]');
delete from public.notifications;

-- What each was told since the last time.
create function pg_temp.told()
returns table (who text, space text, payload jsonb)
language sql
as $$
  with gone as (
    delete from public.notifications n where n.kind = 'month_ended' returning n.*
  )
  select p.display_name, coalesce(s.name, 'own'), g.payload
  from gone g
  join public.profiles p on p.id = g.user_id
  join public.spaces s on s.id = g.space_id
  order by 1, 2;
$$;

-- ---------------------------------------------------------------------------
-- When, and to whom
-- ---------------------------------------------------------------------------

select private.tell_month_ends('2026-12-24');
select is_empty('select * from pg_temp.told()', 'a month going on is not over');

select private.tell_month_ends('2026-12-25');
select results_eq(
  'select * from pg_temp.told()',
  $$values ('Alice', 'own', '{"month": "2026-11-01", "currency": "EUR",
    "income_cents": 245000, "spent_cents": 10000}'::jsonb)$$,
  'a month ends the day the next one starts, whatever this day is'
);

select private.tell_month_ends('2027-01-01');
select private.tell_month_ends('2027-01-02');
select results_eq(
  'select who, space, payload from pg_temp.told()',
  $$select x, 'Home', '{"month": "2026-12-01", "currency": "EUR",
      "income_cents": 0, "spent_cents": 15000}'::jsonb
    from unnest(array['Alice', 'Bob']) x$$,
  'each member is told once, in the main currency of the space'
);

select private.tell_month_ends('2027-01-03');
select results_eq(
  'select who, space from pg_temp.told()',
  $$values ('Alice', 'Home'), ('Bob', 'Home')$$,
  'a missed run is caught up'
);
select private.tell_month_ends('2027-01-04');
select is_empty('select * from pg_temp.told()', 'but not for long');

select private.tell_month_ends('2027-03-01');
select is_empty('select * from pg_temp.told()',
  'a month without any money says nothing');

update public.notification_settings set monthly_summaries = false
where user_id = '22222222-2222-2222-2222-222222222222';
select private.tell_month_ends('2027-01-01');
select results_eq(
  'select who, space from pg_temp.told()',
  $$values ('Alice', 'Home')$$,
  'who does not want the summaries has none'
);
update public.notification_settings set monthly_summaries = true;

-- ---------------------------------------------------------------------------
-- What each member sees
-- ---------------------------------------------------------------------------

-- An expense of Alice's own account counted in Home without being shared: a
-- state the app cannot produce, which RLS hides from Bob all the same.
update public.transaction_splits s
set space_id = '50000000-0000-0000-0000-000000000001',
  category_id = (
    select c.id from public.categories c
    where c.space_id = '50000000-0000-0000-0000-000000000001'
      and c.name_key = 'groceries')
from public.transactions t
where t.id = s.transaction_id and t.raw_label = 'DINNER';
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select private.tell_month_ends('2027-01-01');
select results_eq(
  $$select who, (payload ->> 'spent_cents')::bigint from pg_temp.told()$$,
  $$values ('Alice', 19000::bigint), ('Bob', 15000)$$,
  'the figures are those the app shows the member'
);
select is(
  current_setting('request.jwt.claims'), '{"role": "service_role"}',
  'the caller gets their identity back'
);
select is(
  (select proowner::regrole::text from pg_proc
   where oid = 'private.month_summary_with_rls(uuid,date)'::regprocedure),
  'zeni_member_reader',
  'the function that reads the month runs under row level security'
);

-- ---------------------------------------------------------------------------
-- Access and failures
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true);
set local role authenticated;
select lives_ok(
  'update public.notification_settings set monthly_summaries = false',
  'each decides of their own summaries'
);
select throws_ok(
  $$select private.tell_month_ends(current_date)$$,
  '42501', null, 'only the server tells that a month is over'
);
select throws_ok(
  $$select * from private.month_summary_as(
      '11111111-1111-1111-1111-111111111111',
      '50000000-0000-0000-0000-000000000001', '2026-12-01')$$,
  '42501', null, 'nobody looks through the eyes of someone else'
);
reset role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select results_eq(
  $$select p.display_name, o.monthly_summaries
    from public.notification_settings o
    join public.profiles p on p.id = o.user_id order by 1$$,
  $$values ('Alice', true), ('Bob', false)$$,
  'and changes nothing to those of the others'
);

-- The clock of the job is the one of the server: the month before today.
update public.spaces set budget_month_start_day = extract(
  day from current_date)::integer
where id = '50000000-0000-0000-0000-000000000001';
select pg_temp.bank('joint', jsonb_build_array(jsonb_build_object(
  'label', 'YESTERDAY', 'on', current_date - 1, 'cents', -100)));
delete from public.notifications;
select private.run_daily_notifications();
select results_eq(
  $$select who, space from pg_temp.told() where space = 'Home'$$,
  $$values ('Alice', 'Home')$$,
  'it is part of what runs each morning'
);

create or replace function private.tell_month_ends(p_today date)
returns void language plpgsql as $$
begin
  raise exception 'broken';
end;
$$;
insert into public.notifications (user_id, kind, payload, created_at)
values ('11111111-1111-1111-1111-111111111111', 'change_applied', '{}',
  now() - interval '91 days');
select private.run_daily_notifications();
select is_empty(
  $$select 1 from public.notifications
    where created_at < now() - interval '90 days'$$,
  'and does not stop the rest when it fails'
);

select * from finish();
rollback;
