-- The net worth of a space in its main currency, at the reference rates of the
-- European Central Bank. Shown only to who asks for it: every other figure
-- stays in its own currency.

-- ---------------------------------------------------------------------------
-- The rates
-- ---------------------------------------------------------------------------

-- The last rates published, all of the same day. Public figures, the same for
-- everybody; the euro is there too, at 1.
create table public.exchange_rates (
  currency text primary key check (currency ~ '^[A-Z]{3}$'),
  units_per_euro numeric not null
    check (units_per_euro > 0 and units_per_euro < 1e9),
  -- How many digits its minor unit has, as in the app.
  digits smallint not null,
  published_on date not null
);

alter table public.exchange_rates enable row level security;

create policy exchange_rates_select on public.exchange_rates
for select to authenticated
using (true);

revoke all on public.exchange_rates from public, anon, authenticated;
grant select on public.exchange_rates to authenticated;

-- Replaces the rates with those of p_published_on: a currency that is no
-- longer quoted has no rate any more, rather than an old one. Rates older
-- than those kept change nothing.
create function public.save_exchange_rates(p_published_on date, p_rates jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  saved integer;
begin
  if p_published_on is null or p_published_on > current_date + 1
    or jsonb_typeof(p_rates) is distinct from 'object' or p_rates = '{}' then
    raise exception 'not the rates of a day' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('exchange_rates', 0));
  if exists (
    select 1 from public.exchange_rates where published_on > p_published_on
  ) then
    return 0;
  end if;

  delete from public.exchange_rates where true;
  insert into public.exchange_rates
    (currency, units_per_euro, digits, published_on)
  select r.key, r.value::numeric,
    case when r.key in ('JPY', 'KRW', 'ISK') then 0 else 2 end,
    p_published_on
  from jsonb_each_text(p_rates || '{"EUR": "1"}') r;
  get diagnostics saved = row_count;
  return saved;
end;
$$;

revoke execute on function public.save_exchange_rates(date, jsonb)
  from public, anon, authenticated;
grant execute on function public.save_exchange_rates(date, jsonb)
  to service_role;

-- ---------------------------------------------------------------------------
-- The converted net worth
-- ---------------------------------------------------------------------------

-- One row for a space that holds something to convert into its main currency.
-- The amounts are those the app shows: the expected balance when there is one.
-- Rounded once, on the total. left_out: the currencies without a rate, which
-- the total does not count.
create view public.v_converted_net_worth
with (security_invoker = true)
as
select
  s.id as space_id,
  s.main_currency as currency,
  round(
    sum(
      coalesce(n.expected_balance_cents, n.balance_cents)
        / (r.units_per_euro * power(10::numeric, r.digits))
    ) * m.units_per_euro * power(10::numeric, m.digits)
  )::bigint as total_cents,
  m.published_on as rates_on,
  coalesce(
    array_agg(distinct n.currency order by n.currency)
      filter (where r.currency is null),
    '{}'
  ) as left_out
from public.spaces s
join public.exchange_rates m on m.currency = s.main_currency
join public.v_net_worth n on n.space_id = s.id
left join public.exchange_rates r on r.currency = n.currency
group by s.id, s.main_currency, m.units_per_euro, m.digits, m.published_on
having bool_or(r.currency <> s.main_currency);

revoke all on public.v_converted_net_worth from public, anon, authenticated;
grant select on public.v_converted_net_worth to authenticated;

-- ---------------------------------------------------------------------------
-- Every day
-- ---------------------------------------------------------------------------

create function private.request_exchange_rates()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_url text;
  cron_secret text;
begin
  select decrypted_secret into project_url
  from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into cron_secret
  from vault.decrypted_secrets where name = 'bank_sync_cron_secret';

  if project_url is null or cron_secret is null then
    raise notice 'exchange rates skipped: Vault secrets are missing';
    return;
  end if;

  perform net.http_post(
    url := project_url || '/functions/v1/exchange-rates',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', cron_secret
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
end;
$$;

revoke execute on function private.request_exchange_rates()
  from public, anon, authenticated;

-- The European Central Bank publishes around 16:00 in Frankfurt on working
-- days: 15:30 UTC is after it all year round. The morning run makes up for a
-- failed one.
select cron.schedule(
  'exchange-rates-daily',
  '30 5,15 * * *',
  'select private.request_exchange_rates()'
);
