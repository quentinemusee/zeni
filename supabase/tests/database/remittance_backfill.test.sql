-- One-time history fetch for the remittance lines.
begin;

create extension if not exists pgtap with schema extensions;

select plan(6);

insert into auth.users (id, email, raw_user_meta_data)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values (
  '33333333-3333-3333-3333-333333333333',
  '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank', 'FR',
  now() + interval '180 days'
);

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
select v.id::uuid,
  (select id from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  '33333333-3333-3333-3333-333333333333', v.ref, 'checking', v.ref, 'EUR', false
from (values
  ('a0000000-0000-0000-0000-000000000001', 'old'),
  ('a0000000-0000-0000-0000-000000000002', 'new')
) as v (id, ref);

set local role service_role;

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  $$[{"fingerprint": "o1", "booked_at": "2026-12-01", "amount_cents": -100,
      "currency": "EUR", "raw_label": "CB CAFE", "status": "booked"}]$$::jsonb
);

select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000002', null,
  $$[{"fingerprint": "n1", "booked_at": "2026-12-01", "amount_cents": -100,
      "currency": "EUR", "raw_label": "CB CAFE", "status": "booked",
      "remittance_lines": ["CB CAFE"]}]$$::jsonb
);

select is(
  public.bank_remittance_backfill_needed('a0000000-0000-0000-0000-000000000001'),
  true,
  'an account with transactions lacking lines needs its history'
);

select is(
  public.bank_remittance_backfill_needed('a0000000-0000-0000-0000-000000000002'),
  false,
  'an account whose transactions all have lines does not'
);

select public.bank_remittance_backfill_done('a0000000-0000-0000-0000-000000000001');
select public.bank_remittance_backfill_done('a0000000-0000-0000-0000-000000000001');

select is(
  public.bank_remittance_backfill_needed('a0000000-0000-0000-0000-000000000001'),
  false,
  'an account is fetched whole only once, even if lines are still missing'
);

reset role;

select ok(
  not has_function_privilege(
    'authenticated', 'public.bank_remittance_backfill_needed(uuid)', 'execute'),
  'members cannot read the backfill state'
);

select ok(
  not has_function_privilege(
    'authenticated', 'public.bank_remittance_backfill_done(uuid)', 'execute'),
  'members cannot mark an account as backfilled'
);

select ok(
  not has_function_privilege(
    'anon', 'public.bank_remittance_backfill_needed(uuid)', 'execute'),
  'anon gets nothing'
);

select * from finish();
rollback;
