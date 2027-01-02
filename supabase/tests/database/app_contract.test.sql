-- What the app's tests take for granted about the database.
--
-- Written by app/test/contract/app_contract_test.dart: do not edit. The app's
-- journeys run against a fake server (app/test/support/fake_supabase.dart).
-- Each function it offers must exist here, with the same parameters and kind
-- of result, and each column of its rows with the same type and values.
begin;

create extension if not exists pgtap with schema extensions;

select plan(134);

-- The JSON type of the values of type p_type; null when it can be any.
create function pg_temp.json_type(p_type oid)
returns text
language sql
as $$
  select case
    when t.oid in ('json'::regtype, 'jsonb'::regtype) then null
    when t.typcategory = 'N' then 'number'
    when t.typcategory = 'B' then 'boolean'
    when t.typcategory = 'A' then 'array'
    when t.typcategory = 'P' then 'nothing'
    else 'string'
  end
  from pg_catalog.pg_type t
  where t.oid = p_type
$$;

-- The first difference between the columns that exist (their type by name)
-- and those the fake has (their JSON type or their values by name).
create function pg_temp.column_problem(p_real jsonb, p_fake jsonb)
returns text
language sql
as $$
  select c.key || ' ' || c.problem
  from (
    select
      f.key,
      case
        when r.type is null then 'cannot be read'
        when jsonb_typeof(f.value) = 'string'
          and pg_temp.json_type(r.type) <> f.value #>> '{}'
          then 'is ' || r.type::regtype
        when jsonb_typeof(f.value) = 'array'
          and pg_temp.json_type(r.type) <> 'string'
          then 'is ' || r.type::regtype
        when jsonb_typeof(f.value) = 'array'
          then (
            select 'is never ' || string_agg(v.value, ' or ')
            from jsonb_array_elements_text(f.value) v
            where exists (
              select from pg_catalog.pg_enum e where e.enumtypid = r.type
            ) and not exists (
              select from pg_catalog.pg_enum e
              where e.enumtypid = r.type and e.enumlabel = v.value
            )
          )
      end as problem
    from jsonb_each(p_fake) f
    cross join lateral (select (p_real ->> f.key)::oid as type) r
  ) c
  where c.problem is not null
  order by c.key
  limit 1
$$;

create function pg_temp.table_problem(p_table text, p_fake jsonb)
returns text
language sql
as $$
  select pg_temp.column_problem(
    (
      select jsonb_object_agg(c.name, c.type::bigint)
      from (
        select a.attname as name, a.atttypid as type
        from pg_catalog.pg_attribute a
        where a.attrelid = to_regclass('public.' || p_table)
          and a.attnum > 0
          and not a.attisdropped
          and has_column_privilege(
            'authenticated', a.attrelid, a.attnum, 'select')
        union all
        -- A computed field: the API answers a function of the whole row to who
        -- names it among the columns.
        select f.proname, f.prorettype
        from pg_catalog.pg_proc f
        join pg_catalog.pg_class t on t.oid = to_regclass('public.' || p_table)
        where f.pronamespace = t.relnamespace
          and f.pronargs = 1
          and f.proargtypes[0] = t.reltype
          and has_function_privilege('authenticated', f.oid, 'execute')
      ) c
    ),
    p_fake
  )
$$;

-- How many foreign keys link two tables: the API embeds the rows of one in
-- those of the other when there is exactly one.
create function pg_temp.links(p_table text, p_other text)
returns integer
language sql
as $$
  select count(*)::integer
  from pg_catalog.pg_constraint c
  where c.contype = 'f'
    and (c.conrelid, c.confrelid) in (
      (to_regclass('public.' || p_table), to_regclass('public.' || p_other)),
      (to_regclass('public.' || p_other), to_regclass('public.' || p_table))
    )
$$;

create temp view api_functions as
select
  p.proname as name,
  -- Every parameter, in order: only the last ones can have a default.
  array(
    select a.name
    from unnest(p.proargnames, p.proargmodes)
      with ordinality a (name, mode, position)
    where coalesce(a.mode, 'i') = 'i'
    order by a.position
  ) as parameters,
  p.pronargs - p.pronargdefaults as required,
  case when p.proretset then 'rows' else pg_temp.json_type(p.prorettype) end
    as returns,
  (
    select jsonb_object_agg(a.name, a.type::bigint)
    from unnest(p.proargnames, p.proargmodes, p.proallargtypes)
      a (name, mode, type)
    where a.mode = 't'
  ) as columns,
  has_function_privilege('authenticated', p.oid, 'execute') as allowed
from pg_catalog.pg_proc p
where p.pronamespace = 'public'::regnamespace;

create function pg_temp.function_problem(
  p_name text,
  p_required text[],
  p_optional text[],
  p_returns text
)
returns text
language sql
as $$
  select case
    when f.name is null then 'does not exist'
    when not f.allowed then 'is refused to users'
    when not p_required || p_optional <@ f.parameters
      or not f.parameters[1:f.required] <@ p_required
      then format('takes %s, %s of them required', f.parameters, f.required)
    when f.returns <> p_returns then 'returns ' || f.returns
  end
  from (select 1) one
  left join api_functions f on f.name = p_name
$$;

create function pg_temp.result_problem(p_name text, p_fake jsonb)
returns text
language sql
as $$
  select pg_temp.column_problem(f.columns, p_fake)
  from api_functions f
  where f.name = p_name
$$;

select is(pg_temp.links('shared_expenses', 'transactions'), 1, 'transactions in shared_expenses');
select is(pg_temp.links('shared_expenses', 'shared_expense_shares'), 1, 'shared_expense_shares in shared_expenses');
select is(pg_temp.links('space_requests', 'space_request_votes'), 1, 'space_request_votes in space_requests');
select is(pg_temp.table_problem('profiles', '{"id":"string","display_name":"string","avatar_url":null,"locale":null,"monthly_income_cents":"number","income_visible":"boolean"}'), null, 'table profiles');
select is(pg_temp.table_problem('spaces', '{"id":"string","kind":["personal","shared"],"name":"string","budget_month_start_day":"number","main_currency":"string","main_currency_chosen":"boolean","combined_view":"boolean","shared_expense_mode":["common_balanced"],"expense_split":null}'), null, 'table spaces');
select is(pg_temp.table_problem('accounts', '{"id":"string","owner_space_id":"string","connection_id":"string","kind":["checking","investment","savings"],"name":"string","institution_name":"string","iban_masked":"string","currency":"string","balance_cents":"number","balance_at":"string","expected_balance_cents":"number","is_card":"boolean"}'), null, 'table accounts');
select is(pg_temp.table_problem('bank_connections', '{"id":"string","institution_name":"string","institution_country":"string","consent_expires_at":"string","status":["active"],"last_synced_at":"string"}'), null, 'table bank_connections');
select is(pg_temp.table_problem('categories', '{"id":"string","space_id":"string","parent_id":"string","name_key":"string","name":"string","icon":"string","color":"string","system_kind":["income","savings","transfer","uncategorized"],"position":"number","hidden":"boolean","created_by":"string"}'), null, 'table categories');
select is(pg_temp.table_problem('v_transactions', '{"id":"string","account_id":"string","space_id":"string","booked_at":"string","amount_cents":"number","currency":"string","raw_label":"string","normalized_label":"string","counterparty":"string","status":["booked","pending"],"transfer_pair_id":"string","split_count":"number","category_id":"string","manually_categorized":"boolean","version":"number","shared_space_id":"string","paid_by":"string"}'), null, 'table v_transactions');
select is(pg_temp.table_problem('transaction_splits', '{"id":"string","transaction_id":"string","space_id":"string","category_id":"string","amount_cents":"number"}'), null, 'table transaction_splits');
select is(pg_temp.table_problem('categorization_rules', '{"id":"string","space_id":"string","match_kind":["contains","exact"],"pattern":"string","category_id":"string","hits":"number"}'), null, 'table categorization_rules');
select is(pg_temp.table_problem('provision_matches', '{"transaction_id":"string","provision_id":"string","kind":["manual"]}'), null, 'table provision_matches');
select is(pg_temp.table_problem('ignored_series', '{"space_id":"string","signature":"string","direction":"number","currency":"string","created_at":"string"}'), null, 'table ignored_series');
select is(pg_temp.table_problem('shared_expenses', '{"transaction_id":"string","space_id":"string","amount_cents":"number","payer_id":"string","balanced":"boolean"}'), null, 'table shared_expenses');
select is(pg_temp.table_problem('settlements', '{"id":"string","space_id":"string","from_user":"string","to_user":"string","amount_cents":"number","currency":"string","transaction_id":null,"created_at":"string"}'), null, 'table settlements');
select is(pg_temp.table_problem('contribution_plans', '{"space_id":"string","valid_from":"string","mode":["equal"],"need_cents":"number","computed_cents":"number","currency":"string","due_day":"number","shares":"object"}'), null, 'table contribution_plans');
select is(pg_temp.table_problem('account_imports', '{"id":["import"],"account_id":"string","created_at":"string","added_count":"number"}'), null, 'table account_imports');
select is(pg_temp.table_problem('space_requests', '{"id":"string","space_id":"string","kind":["budget","main_currency","provision"],"payload":"object","previous":null,"status":["applied","pending"],"created_by":"string","decided_by":"string","created_at":"string"}'), null, 'table space_requests');
select is(pg_temp.table_problem('account_visibilities', '{"account_id":"string","space_id":"string","level":["balance"]}'), null, 'table account_visibilities');
select is(pg_temp.table_problem('account_sources', '{"account_id":"string","owner_id":"string"}'), null, 'table account_sources');
select is(pg_temp.table_problem('notifications', '{"id":"string","space_id":"string","kind":["budget_threshold","change_request","consent_expiring","contribution_missing","large_expense","month_ended","new_subscription"],"payload":"object","created_at":"string","read_at":"string"}'), null, 'table notifications');
select is(pg_temp.table_problem('notification_settings', '{"user_id":"string","discreet":"boolean","budget_alerts":"boolean","consent_reminders":"boolean","change_requests":"boolean","applied_changes":"boolean","new_subscriptions":"boolean","large_expense_cents":"number","contribution_reminders":"boolean","monthly_summaries":"boolean"}'), null, 'table notification_settings');
select is(pg_temp.table_problem('alert_thresholds', '{"user_id":"string","budget_id":"string","percents":"array"}'), null, 'table alert_thresholds');
select is(pg_temp.table_problem('space_alert_mutes', '{"user_id":"string","space_id":"string"}'), null, 'table space_alert_mutes');
select is(pg_temp.table_problem('v_net_worth', '{"space_id":"string","kind":["checking","investment","savings"],"currency":"string","balance_cents":"number","account_count":"number","expected_balance_cents":"number"}'), null, 'table v_net_worth');
select is(pg_temp.table_problem('v_converted_net_worth', '{"space_id":"string","currency":"string","total_cents":"number","rates_on":"string","left_out":"array"}'), null, 'table v_converted_net_worth');
select is(pg_temp.table_problem('transactions', '{"currency":"string"}'), null, 'table transactions');
select is(pg_temp.table_problem('shared_expense_shares', '{"user_id":"string","amount_cents":"number"}'), null, 'table shared_expense_shares');
select is(pg_temp.table_problem('space_request_votes', '{"user_id":"string","accepted":"boolean"}'), null, 'table space_request_votes');
select is(pg_temp.function_problem('transaction_versions', '{}', '{}', 'array'), null, 'function transaction_versions');
select is(pg_temp.function_problem('set_transaction_category', '{p_transaction_id, p_category_id, p_learn, p_apply_to_past}', '{}', 'number'), null, 'function set_transaction_category');
select is(pg_temp.function_problem('split_transaction', '{p_transaction_id, p_splits}', '{}', null), null, 'function split_transaction');
select is(pg_temp.function_problem('create_category', '{p_space_id, p_parent_id, p_name, p_icon, p_color}', '{}', 'string'), null, 'function create_category');
select is(pg_temp.function_problem('update_category', '{p_category_id, p_name, p_icon, p_color}', '{}', null), null, 'function update_category');
select is(pg_temp.function_problem('move_category', '{p_category_id, p_parent_id}', '{}', null), null, 'function move_category');
select is(pg_temp.function_problem('set_category_hidden', '{p_category_id, p_hidden}', '{}', null), null, 'function set_category_hidden');
select is(pg_temp.function_problem('reorder_categories', '{p_space_id, p_parent_id, p_category_ids}', '{}', null), null, 'function reorder_categories');
select is(pg_temp.function_problem('delete_category', '{p_category_id}', '{}', null), null, 'function delete_category');
select is(pg_temp.function_problem('create_categorization_rule', '{p_space_id, p_fragment, p_category_id}', '{}', null), null, 'function create_categorization_rule');
select is(pg_temp.function_problem('delete_categorization_rule', '{p_rule_id}', '{}', null), null, 'function delete_categorization_rule');
select is(pg_temp.function_problem('create_manual_account', '{p_space_id, p_name, p_kind, p_balance_cents, p_currency, p_institution_name}', '{}', 'string'), null, 'function create_manual_account');
select is(pg_temp.function_problem('update_manual_account', '{p_account_id, p_name, p_kind, p_balance_cents, p_institution_name}', '{}', null), null, 'function update_manual_account');
select is(pg_temp.function_problem('delete_manual_account', '{p_account_id}', '{}', null), null, 'function delete_manual_account');
select is(pg_temp.function_problem('set_account_kind', '{p_account_id, p_kind}', '{}', null), null, 'function set_account_kind');
select is(pg_temp.function_problem('budget_month_bounds', '{p_space_id, p_month}', '{}', 'rows'), null, 'function budget_month_bounds');
select is(pg_temp.result_problem('budget_month_bounds', '{"starts_on":"string","ends_on":"string"}'), null, 'result of budget_month_bounds');
select is(pg_temp.function_problem('month_summary', '{p_space_id, p_month}', '{}', 'rows'), null, 'function month_summary');
select is(pg_temp.result_problem('month_summary', '{"currency":"string","income_cents":"number","spent_cents":"number","saved_cents":"number"}'), null, 'result of month_summary');
select is(pg_temp.function_problem('month_summaries', '{p_space_id, p_until, p_months}', '{}', 'rows'), null, 'function month_summaries');
select is(pg_temp.result_problem('month_summaries', '{"month":"string","currency":"string","income_cents":"number","spent_cents":"number","saved_cents":"number"}'), null, 'result of month_summaries');
select is(pg_temp.function_problem('uncounted_spending', '{p_space_id, p_month}', '{}', 'rows'), null, 'function uncounted_spending');
select is(pg_temp.result_problem('uncounted_spending', '{"currency":"string","spent_cents":"number"}'), null, 'result of uncounted_spending');
select is(pg_temp.function_problem('set_space_currency', '{p_space_id, p_currency}', '{}', null), null, 'function set_space_currency');
select is(pg_temp.function_problem('budget_progress', '{p_space_id, p_month}', '{}', 'rows'), null, 'function budget_progress');
select is(pg_temp.result_problem('budget_progress', '{"budget_id":"string","category_id":"string","currency":"string","amount_cents":"number","rollover":"boolean","carried_cents":"number","available_cents":"number","spent_cents":"number"}'), null, 'result of budget_progress');
select is(pg_temp.function_problem('savings_goal_progress', '{p_space_id, p_month}', '{}', 'rows'), null, 'function savings_goal_progress');
select is(pg_temp.result_problem('savings_goal_progress', '{"goal_id":"string","kind":["monthly","project"],"name":"string","currency":"string","target_cents":"number","due_on":"string","account_id":null,"saved_cents":"number","months_left":"number","monthly_effort_cents":"number"}'), null, 'result of savings_goal_progress');
select is(pg_temp.function_problem('set_budget', '{p_space_id, p_category_id, p_amount_cents, p_rollover}', '{}', null), null, 'function set_budget');
select is(pg_temp.function_problem('delete_budget', '{p_budget_id}', '{}', null), null, 'function delete_budget');
select is(pg_temp.function_problem('set_monthly_savings_goal', '{p_space_id, p_target_cents}', '{}', null), null, 'function set_monthly_savings_goal');
select is(pg_temp.function_problem('create_project', '{p_space_id, p_name, p_target_cents, p_due_on, p_account_id, p_saved_cents}', '{}', null), null, 'function create_project');
select is(pg_temp.function_problem('update_project', '{p_project_id, p_name, p_target_cents, p_due_on, p_account_id, p_saved_cents}', '{}', null), null, 'function update_project');
select is(pg_temp.function_problem('delete_savings_goal', '{p_goal_id}', '{}', null), null, 'function delete_savings_goal');
select is(pg_temp.function_problem('set_budget_month_start_day', '{p_space_id, p_day}', '{}', null), null, 'function set_budget_month_start_day');
select is(pg_temp.function_problem('provision_progress', '{p_space_id, p_month}', '{}', 'rows'), null, 'function provision_progress');
select is(pg_temp.result_problem('provision_progress', '{"provision_id":"string","name":"string","currency":"string","amount_cents":"number","category_id":"string","signature":null,"due_dates":"array","share_cents":"number","reserved_cents":"number","next_due_on":"string","next_months_left":"number","next_reserved_cents":"number","last_due_on":"string","last_transaction_id":"string","last_paid_cents":"number","last_shortfall_cents":"number"}'), null, 'result of provision_progress');
select is(pg_temp.function_problem('recurring_series', '{p_space_id}', '{}', 'rows'), null, 'function recurring_series');
select is(pg_temp.result_problem('recurring_series', '{"signature":"string","account_id":"string","currency":"string","amount_cents":"number","last_booked_on":"string","next_due_on":"string","expected":"boolean"}'), null, 'result of recurring_series');
select is(pg_temp.function_problem('balance_header', '{p_space_id}', '{}', 'rows'), null, 'function balance_header');
select is(pg_temp.result_problem('balance_header', '{"currency":"string","balance_cents":"number","reserved_cents":"number","planned_out_cents":"number","planned_in_cents":"number","available_cents":"number","month_end_cents":"number"}'), null, 'result of balance_header');
select is(pg_temp.function_problem('create_provision', '{p_space_id, p_name, p_amount_cents, p_category_id, p_due_dates, p_source_transaction_id}', '{}', 'string'), null, 'function create_provision');
select is(pg_temp.function_problem('update_provision', '{p_provision_id, p_name, p_amount_cents, p_category_id, p_due_dates, p_source_transaction_id}', '{}', null), null, 'function update_provision');
select is(pg_temp.function_problem('ignore_recurring_series', '{p_space_id, p_signature, p_amount_cents, p_currency}', '{}', null), null, 'function ignore_recurring_series');
select is(pg_temp.function_problem('restore_recurring_series', '{p_space_id, p_signature, p_amount_cents, p_currency}', '{}', null), null, 'function restore_recurring_series');
select is(pg_temp.function_problem('delete_provision', '{p_provision_id}', '{}', null), null, 'function delete_provision');
select is(pg_temp.function_problem('link_provision', '{p_transaction_id, p_provision_id}', '{}', null), null, 'function link_provision');
select is(pg_temp.function_problem('unlink_provision', '{p_transaction_id}', '{}', null), null, 'function unlink_provision');
select is(pg_temp.function_problem('space_member_profiles', '{p_space_id}', '{}', 'rows'), null, 'function space_member_profiles');
select is(pg_temp.result_problem('space_member_profiles', '{"user_id":"string","display_name":"string","avatar_url":null,"role":["member","owner"],"trust_all":"boolean","joined_at":"string","monthly_income_cents":"number"}'), null, 'result of space_member_profiles');
select is(pg_temp.function_problem('invitation_preview', '{p_token}', '{}', 'rows'), null, 'function invitation_preview');
select is(pg_temp.result_problem('invitation_preview', '{"space_id":"string","space_name":"string","member_count":"number","is_member":"boolean","invited_by":"string"}'), null, 'result of invitation_preview');
select is(pg_temp.function_problem('create_shared_space', '{p_name}', '{}', 'string'), null, 'function create_shared_space');
select is(pg_temp.function_problem('rename_space', '{p_space_id, p_name}', '{}', null), null, 'function rename_space');
select is(pg_temp.function_problem('create_space_invitation', '{p_space_id}', '{}', 'string'), null, 'function create_space_invitation');
select is(pg_temp.function_problem('accept_space_invitation', '{p_token}', '{}', 'string'), null, 'function accept_space_invitation');
select is(pg_temp.function_problem('leave_space', '{p_space_id}', '{}', null), null, 'function leave_space');
select is(pg_temp.function_problem('set_account_visibility', '{p_account_id, p_space_id, p_level}', '{}', null), null, 'function set_account_visibility');
select is(pg_temp.function_problem('move_account', '{p_account_id, p_space_id}', '{}', null), null, 'function move_account');
select is(pg_temp.function_problem('share_account', '{p_account_id, p_space_id}', '{}', 'string'), null, 'function share_account');
select is(pg_temp.function_problem('merge_common_account', '{p_account_id, p_into}', '{}', null), null, 'function merge_common_account');
select is(pg_temp.function_problem('unshare_account', '{p_account_id}', '{}', null), null, 'function unshare_account');
select is(pg_temp.function_problem('set_trust_all', '{p_space_id, p_trust}', '{}', null), null, 'function set_trust_all');
select is(pg_temp.function_problem('set_combined_view', '{p_space_id, p_enabled}', '{}', null), null, 'function set_combined_view');
select is(pg_temp.function_problem('set_shared_expense_mode', '{p_space_id, p_mode}', '{}', null), null, 'function set_shared_expense_mode');
select is(pg_temp.function_problem('set_expense_split', '{p_space_id, p_split}', '{}', null), null, 'function set_expense_split');
select is(pg_temp.function_problem('respond_to_request', '{p_request_id, p_accept}', '{}', null), null, 'function respond_to_request');
select is(pg_temp.function_problem('cancel_request', '{p_request_id}', '{}', null), null, 'function cancel_request');
select is(pg_temp.function_problem('revert_request', '{p_request_id}', '{}', null), null, 'function revert_request');
select is(pg_temp.function_problem('space_balance', '{p_space_id}', '{}', 'rows'), null, 'function space_balance');
select is(pg_temp.result_problem('space_balance', '{"currency":"string","user_id":"string","net_cents":"number"}'), null, 'result of space_balance');
select is(pg_temp.function_problem('space_settle_plan', '{p_space_id}', '{}', 'rows'), null, 'function space_settle_plan');
select is(pg_temp.result_problem('space_settle_plan', '{"currency":"string","from_user":"string","to_user":"string","amount_cents":"number"}'), null, 'result of space_settle_plan');
select is(pg_temp.function_problem('settle_plan_payments', '{p_space_id}', '{}', 'rows'), null, 'function settle_plan_payments');
select is(pg_temp.result_problem('settle_plan_payments', '{"currency":"string","from_user":"string","to_user":"string","booked_on":"string"}'), null, 'result of settle_plan_payments');
select is(pg_temp.function_problem('share_expense', '{p_transaction_id, p_space_id, p_amount_cents, p_shares}', '{}', null), null, 'function share_expense');
select is(pg_temp.function_problem('set_shared_expense_shares', '{p_transaction_id, p_shares}', '{}', null), null, 'function set_shared_expense_shares');
select is(pg_temp.function_problem('set_shared_expense_category', '{p_transaction_id, p_category_id}', '{}', null), null, 'function set_shared_expense_category');
select is(pg_temp.function_problem('unshare_expense', '{p_transaction_id}', '{}', null), null, 'function unshare_expense');
select is(pg_temp.function_problem('record_settlement', '{p_space_id, p_from, p_to, p_amount_cents, p_currency}', '{}', null), null, 'function record_settlement');
select is(pg_temp.function_problem('delete_settlement', '{p_settlement_id}', '{}', null), null, 'function delete_settlement');
select is(pg_temp.function_problem('contribution_need', '{p_space_id, p_month}', '{}', 'rows'), null, 'function contribution_need');
select is(pg_temp.result_problem('contribution_need', '{"kind":["budget","provision","recurring"],"item_id":"string","currency":"string","amount_cents":"number"}'), null, 'result of contribution_need');
select is(pg_temp.function_problem('contribution_months', '{p_space_id}', '{}', 'rows'), null, 'function contribution_months');
select is(pg_temp.result_problem('contribution_months', '{"month":"string","user_id":"string","currency":"string","expected_cents":"number","received_cents":"number","extra_cents":"number","due_on":"string","arrived_on":"string","is_late":"boolean"}'), null, 'result of contribution_months');
select is(pg_temp.function_problem('contribution_transfers', '{p_space_id}', '{}', 'rows'), null, 'function contribution_transfers');
select is(pg_temp.result_problem('contribution_transfers', '{"transaction_id":"string","status":["known"],"user_id":"string","month":"string","exceptional":"boolean"}'), null, 'result of contribution_transfers');
select is(pg_temp.function_problem('set_contribution', '{p_transaction_id, p_user_id}', '{}', null), null, 'function set_contribution');
select is(pg_temp.function_problem('propose_contributions', '{p_space_id, p_mode, p_need_cents, p_due_day}', '{p_shares}', null), null, 'function propose_contributions');
select is(pg_temp.function_problem('stop_contributions', '{p_space_id}', '{}', null), null, 'function stop_contributions');
select is(pg_temp.function_problem('preview_import', '{p_account_id, p_lines}', '{}', 'object'), null, 'function preview_import');
select is(pg_temp.function_problem('import_lines', '{p_import_id, p_account_id, p_lines}', '{p_balance_cents}', 'number'), null, 'function import_lines');
select is(pg_temp.function_problem('undo_import', '{p_import_id}', '{}', null), null, 'function undo_import');
select is(pg_temp.function_problem('offline_kinds', '{}', '{}', 'array'), null, 'function offline_kinds');
select is(pg_temp.function_problem('sort_transaction_once', '{p_operation_id, p_made_by, p_transaction_id, p_category_id}', '{p_apply_to_past, p_seen}', 'string'), null, 'function sort_transaction_once');
select is(pg_temp.function_problem('split_transaction_once', '{p_operation_id, p_made_by, p_transaction_id, p_splits}', '{p_seen}', 'string'), null, 'function split_transaction_once');
select is(pg_temp.function_problem('set_manual_balance_once', '{p_operation_id, p_made_by, p_account_id, p_balance_cents}', '{p_seen_cents, p_seen_at}', 'string'), null, 'function set_manual_balance_once');
select is(pg_temp.function_problem('share_expense_once', '{p_operation_id, p_made_by, p_transaction_id, p_sharing}', '{p_seen}', 'string'), null, 'function share_expense_once');
select is(pg_temp.function_problem('record_settlement_once', '{p_operation_id, p_made_by, p_space_id, p_from, p_to, p_amount_cents, p_currency}', '{p_seen}', 'string'), null, 'function record_settlement_once');
select is(pg_temp.function_problem('register_device', '{p_token, p_locale}', '{}', null), null, 'function register_device');
select is(pg_temp.function_problem('unregister_device', '{p_token}', '{}', null), null, 'function unregister_device');
select is(pg_temp.function_problem('mark_notifications_read', '{p_until}', '{}', null), null, 'function mark_notifications_read');
select is(pg_temp.function_problem('set_alert_thresholds', '{p_budget_id, p_percents}', '{}', null), null, 'function set_alert_thresholds');
select is(pg_temp.function_problem('reset_alert_thresholds', '{p_budget_id}', '{}', null), null, 'function reset_alert_thresholds');
select is(pg_temp.function_problem('set_space_alerts', '{p_space_id, p_enabled}', '{}', null), null, 'function set_space_alerts');

select * from finish();
rollback;
