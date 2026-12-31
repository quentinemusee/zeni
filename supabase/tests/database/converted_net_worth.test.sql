-- The net worth in the main currency, at the rates of the European Central
-- Bank.
begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

-- Alice has euros, francs, yens and pesos; Bob has euros only.
insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{}');

select set_config('test.space', id::text, true) from public.spaces
where personal_owner_id = '11111111-1111-1111-1111-111111111111';
select set_config('test.bob_space', id::text, true) from public.spaces
where personal_owner_id = '22222222-2222-2222-2222-222222222222';

insert into public.accounts
  (owner_space_id, kind, name, currency, balance_cents, expected_balance_cents)
values
  (current_setting('test.space')::uuid, 'checking', 'Main', 'EUR', 99999, 100000),
  (current_setting('test.space')::uuid, 'checking', 'Second', 'EUR', 0, null),
  (current_setting('test.space')::uuid, 'savings', 'Geneva', 'CHF', 92100, null),
  (current_setting('test.bob_space')::uuid, 'checking', 'Main', 'EUR', 5000, null);

-- What a member reads, as that member.
create function pg_temp.converted(p_user uuid)
returns table (
  space_id uuid, currency text, total_cents bigint, rates_on date,
  left_out text[]
)
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  set local role authenticated;
  return query select v.space_id, v.currency, v.total_cents, v.rates_on,
    v.left_out from public.v_converted_net_worth v;
  reset role;
end;
$$;

select is_empty(
  $$select * from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  'nothing is converted without rates'
);

-- ---------------------------------------------------------------------------
-- The rates
-- ---------------------------------------------------------------------------

select is(
  public.save_exchange_rates(
    current_date - 1, '{"CHF": "0.9210", "JPY": "172.23", "USD": "1.0597"}'),
  4, 'the rates of a day are saved, with the euro');
select results_eq(
  $$select currency, units_per_euro, digits::int, published_on
    from public.exchange_rates order by currency$$,
  $$values ('CHF', 0.9210, 2, current_date - 1),
    ('EUR', 1::numeric, 2, current_date - 1),
    ('JPY', 172.23, 0, current_date - 1),
    ('USD', 1.0597, 2, current_date - 1)$$,
  'each with its date and the digits of its minor unit');

select is(
  public.save_exchange_rates(current_date - 2, '{"CHF": "2"}'), 0,
  'older rates change nothing');
select is(
  (select units_per_euro from public.exchange_rates where currency = 'CHF'),
  0.9210, 'and those kept are still there');

select throws_ok(
  $$select public.save_exchange_rates(current_date + 30, '{"CHF": "1"}')$$,
  '22023', null, 'a day to come would stop every update until then');
select throws_ok(
  $$select public.save_exchange_rates(null, '{"CHF": "1"}')$$,
  '22023', null, 'rates have a day');
select throws_ok(
  $$select public.save_exchange_rates(current_date, '{}')$$,
  '22023', null, 'an empty answer does not erase the rates');
select throws_ok(
  $$select public.save_exchange_rates(current_date, '["CHF"]')$$,
  '22023', null, 'nor one that is no list of rates');
select throws_ok(
  $$select public.save_exchange_rates(current_date, '{"CHF": "0"}')$$,
  '23514', null, 'a rate is above zero');
select is((select count(*)::int from public.exchange_rates), 4,
  'a refused answer leaves the rates as they were');

-- ---------------------------------------------------------------------------
-- The conversion
-- ---------------------------------------------------------------------------

select results_eq(
  $$select * from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  $$values (current_setting('test.space')::uuid, 'EUR', 200000::bigint,
    current_date - 1, '{}'::text[])$$,
  'the francs are added in euros, to the expected balance');
select is_empty(
  $$select * from pg_temp.converted('22222222-2222-2222-2222-222222222222')$$,
  'a space in one currency has nothing to convert, nor sees another space');

insert into public.accounts
  (owner_space_id, kind, name, currency, balance_cents)
values
  (current_setting('test.space')::uuid, 'savings', 'Tokyo', 'JPY', 17223),
  (current_setting('test.space')::uuid, 'savings', 'Buenos Aires', 'ARS', 5000);
select results_eq(
  $$select total_cents, left_out
    from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  $$values (210000::bigint, '{ARS}'::text[])$$,
  'yens have no cents, and a currency without a rate is told, not counted');

update public.spaces set main_currency = 'JPY', main_currency_chosen = true
where id = current_setting('test.space')::uuid;
select results_eq(
  $$select currency, total_cents
    from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  $$values ('JPY', 361683::bigint)$$,
  'the total is in the main currency, in its own minor unit');

update public.spaces set main_currency = 'ARS'
where id = current_setting('test.space')::uuid;
select is_empty(
  $$select * from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  'without a rate for the main currency there is no total');

update public.spaces set main_currency = 'USD'
where id = current_setting('test.space')::uuid;
select is(
  (select total_cents
   from pg_temp.converted('11111111-1111-1111-1111-111111111111')),
  222537::bigint, 'it may be a currency the space holds nothing in');

update public.spaces set main_currency = 'EUR'
where id = current_setting('test.space')::uuid;
select is(public.save_exchange_rates(current_date, '{"USD": "1.06"}'), 2,
  'the rates of the next day replace the others');
select is_empty(
  $$select * from pg_temp.converted('11111111-1111-1111-1111-111111111111')$$,
  'a currency no longer quoted keeps no old rate');

-- ---------------------------------------------------------------------------
-- Who may do what
-- ---------------------------------------------------------------------------

select ok(
  not has_function_privilege(
    'authenticated', 'public.save_exchange_rates(date, jsonb)', 'execute')
  and not has_function_privilege(
    'anon', 'public.save_exchange_rates(date, jsonb)', 'execute')
  and has_function_privilege(
    'service_role', 'public.save_exchange_rates(date, jsonb)', 'execute'),
  'only the server saves rates');
select ok(
  not has_table_privilege('anon', 'public.exchange_rates', 'select')
  and not has_table_privilege('anon', 'public.v_converted_net_worth', 'select')
  and not has_table_privilege(
    'authenticated', 'public.exchange_rates', 'insert, update, delete'),
  'a visitor reads nothing, and a user writes nothing');

select is(
  (select schedule from cron.job where jobname = 'exchange-rates-daily'),
  '30 5,15 * * *', 'the rates are asked for twice a day');
select lives_ok('select private.request_exchange_rates()',
  'without the secrets, nothing is asked');
select vault.create_secret('https://project.test', 'project_url');
select vault.create_secret('cron-secret', 'bank_sync_cron_secret');
select private.request_exchange_rates();
select is(
  (select count(*)::int from net.http_request_queue
   where url = 'https://project.test/functions/v1/exchange-rates'
     and headers ->> 'x-cron-secret' = 'cron-secret'),
  1, 'with them, the function is called with the secret');

select * from finish();
rollback;
