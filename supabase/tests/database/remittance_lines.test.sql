-- Remittance lines stored one by one by the bank ingest.
begin;

create extension if not exists pgtap with schema extensions;

select plan(5);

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
values (
  'a0000000-0000-0000-0000-000000000001',
  (select id from public.spaces
   where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
  '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Main',
  'EUR', false
);

set local role service_role;

-- t1 comes with its lines, t2 and t3 from a sync that did not send them.
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  $$[
    {"fingerprint": "t1", "booked_at": "2026-12-01", "amount_cents": -1250,
     "currency": "EUR", "raw_label": "CB CAFE PARIS", "status": "booked",
     "remittance_lines": ["CB CAFE", "PARIS"]},
    {"fingerprint": "t2", "booked_at": "2026-12-02", "amount_cents": -800,
     "currency": "EUR", "raw_label": "CB BOULANGERIE", "status": "booked"},
    {"provider_tx_id": "ref-3", "fingerprint": "t3", "booked_at": "2026-12-03",
     "amount_cents": -900, "currency": "EUR", "raw_label": "PRLV EDF",
     "status": "booked"}
  ]$$::jsonb
);

select is(
  (select remittance_lines from public.transactions where fingerprint = 't1'),
  array['CB CAFE', 'PARIS'],
  'the lines are stored in the bank''s order'
);

select is(
  (select remittance_lines from public.transactions where fingerprint = 't2'),
  null::text[],
  'the lines are null when they were not sent'
);

-- The next sync sends the lines of all three, t3 under another fingerprint.
select is(
  public.bank_ingest_transactions(
    'a0000000-0000-0000-0000-000000000001', null,
    $$[
      {"fingerprint": "t1", "booked_at": "2026-12-01", "amount_cents": -1250,
       "currency": "EUR", "raw_label": "CB CAFE PARIS", "status": "booked",
       "remittance_lines": ["CB CAFE PARIS"]},
      {"fingerprint": "t2", "booked_at": "2026-12-02", "amount_cents": -800,
       "currency": "EUR", "raw_label": "CB BOULANGERIE", "status": "booked",
       "remittance_lines": ["CB BOULANGERIE"]},
      {"provider_tx_id": "ref-3", "fingerprint": "t3-new",
       "booked_at": "2026-12-03", "amount_cents": -900, "currency": "EUR",
       "raw_label": "PRLV EDF", "status": "booked",
       "remittance_lines": ["PRLV", "EDF"]}
    ]$$::jsonb
  ),
  0,
  'a sync sending the lines of known transactions inserts nothing'
);

select results_eq(
  $$select fingerprint, remittance_lines from public.transactions
    where fingerprint in ('t2', 't3') order by fingerprint$$,
  $$values ('t2', array['CB BOULANGERIE']), ('t3', array['PRLV', 'EDF'])$$,
  'missing lines are filled in, by fingerprint or bank reference'
);

select is(
  (select remittance_lines from public.transactions where fingerprint = 't1'),
  array['CB CAFE', 'PARIS'],
  'lines already stored are kept'
);

select * from finish();
rollback;
