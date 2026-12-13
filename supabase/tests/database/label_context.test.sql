-- Context words at the end of signatures (milestone 3).
begin;

create extension if not exists pgtap with schema extensions;

select plan(7);

insert into auth.users (id, email, raw_user_meta_data)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}');

insert into public.bank_connections
  (id, owner_id, provider, institution_name, institution_country,
   consent_expires_at)
values
  ('33333333-3333-3333-3333-333333333333',
   '11111111-1111-1111-1111-111111111111', 'enable_banking', 'Mock Bank',
   'FR', now() + interval '180 days');

insert into public.accounts
  (id, owner_space_id, connection_id, provider_account_ref, kind, name,
   currency, is_card)
values
  ('a0000000-0000-0000-0000-000000000001',
   (select id from public.spaces
    where personal_owner_id = '11111111-1111-1111-1111-111111111111'),
   '33333333-3333-3333-3333-333333333333', 'ref-1', 'checking', 'Alice',
   'EUR', false);

-- 60 plain card payments, so that the bank's words can be measured, then
-- merchants followed by a city (TOULOUSE after 5 merchants, LABEGE after 2).
select set_config('test.payload', (
  select jsonb_agg(jsonb_build_object(
    'fingerprint', 'f' || i,
    'booked_at', '2026-11-01',
    'amount_cents', -100 - i,
    'currency', 'EUR',
    'raw_label', label,
    'status', 'booked'
  ))
  from (
    select i, 'CARTE 01/11 MERCHANT'
      || translate(i::text, '0123456789', 'ABCDEFGHIJ') as label
    from generate_series(0, 59) as i
    union all
    select 100 + row_number() over (), label
    from unnest(array[
      'CARTE 02/11 SHOPA TOULOUSE',
      'CARTE 02/11 SHOPB TOULOUSE',
      'CARTE 02/11 SHOPC TOULOUSE FR',
      'CARTE 02/11 SHOPD TOULOUSE',
      'CARTE 02/11 SHOPE TOULOUSE PLAGE',
      'CARTE 02/11 SHOPF LABEGE',
      'CARTE 02/11 SHOPG LABEGE'
    ]) as label
  ) labels
)::text, true);

set local role service_role;
select public.bank_ingest_transactions(
  'a0000000-0000-0000-0000-000000000001', null,
  current_setting('test.payload')::jsonb
);
reset role;

create function pg_temp.sig(p_label text)
returns text
language sql
as $$
  select signature from public.transactions
  where raw_label = p_label
$$;

select ok(
  exists (select 1 from private.label_context
          where institution_name = 'Mock Bank' and token = 'TOULOUSE'),
  'a word that follows many merchants is measured as context'
);

select ok(
  not exists (select 1 from private.label_context
              where institution_name = 'Mock Bank' and token = 'LABEGE'),
  'a word that follows few merchants is not context'
);

select is(
  pg_temp.sig('CARTE 02/11 SHOPA TOULOUSE'),
  'SHOPA',
  'context at the end of a signature is dropped'
);

select is(
  pg_temp.sig('CARTE 02/11 SHOPE TOULOUSE PLAGE'),
  'SHOPE TOULOUSE PLAGE',
  'context in the middle of a signature stays'
);

select is(
  pg_temp.sig('CARTE 02/11 SHOPF LABEGE'),
  'SHOPF LABEGE',
  'a word that is not context stays at the end'
);

select is(
  private.without_trailing_context('Mock Bank', 'TOULOUSE'),
  'TOULOUSE',
  'the first word always stays'
);

select is(
  pg_temp.sig('CARTE 01/11 MERCHANTB'),
  'MERCHANTB',
  'signatures without context are unchanged'
);

select * from finish();

rollback;
