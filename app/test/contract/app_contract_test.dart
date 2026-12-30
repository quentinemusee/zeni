import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';

/// Writes down what the fake server takes for granted about the real one, as
/// pgTAP tests: a journey that works against the fake says nothing if the
/// function it calls or the column it reads has another name in Postgres.
///
/// After a change of the fake: `flutter test --update-goldens test/contract`.
void main() {
  test('the fake server follows the schema the pgTAP tests check', () {
    final file = File('../supabase/tests/database/app_contract.test.sql');
    final contract = _contract(FakeSupabase());
    if (autoUpdateGoldenFiles) {
      file.writeAsStringSync(contract);
      return;
    }
    expect(
      file.readAsStringSync().replaceAll('\r\n', '\n'),
      contract,
      reason:
          'The fake server changed. Run '
          'flutter test --update-goldens test/contract, then the pgTAP tests.',
    );
  });
}

/// The tables whose rows come inside those of another one.
const _embedded = {
  'transactions',
  'shared_expense_shares',
  'space_request_votes',
};

String _contract(FakeSupabase server) {
  // What starts empty: columns, tables, the only kind of notification
  // Camille has not received, and what a second currency brings.
  server.data.addSwissAccount();
  server.functions['set_space_currency']!.run({
    'p_space_id': DemoHousehold.homeSpace,
    'p_currency': 'CHF',
  });
  server.data.profiles.single['monthly_income_cents'] = 240000;
  server.data.debtPaidOn = '2026-12-10';
  server.data.notifications.add({
    'id': 'notification-contribution',
    'space_id': DemoHousehold.homeSpace,
    'kind': 'contribution_missing',
    'payload': const <String, Object?>{},
    'created_at': '2026-12-08T04:00:00Z',
    'read_at': null,
  });
  server.functions['link_provision']!.run({
    'p_transaction_id': server.data.transactions.first['id'],
    'p_provision_id': server.data.provisions.first['provision_id'],
  });
  server.functions['set_space_alerts']!.run({
    'p_space_id': DemoHousehold.homeSpace,
    'p_enabled': false,
  });
  server.functions['import_lines']!.run({
    'p_import_id': 'import',
    'p_account_id': DemoHousehold.pea,
    'p_lines': [
      {
        'line': 0,
        'booked_at': '2026-12-01',
        'amount_cents': 1200,
        'raw_label': 'DIVIDENDE',
        'choice': 'new',
      },
    ],
  });
  final checks = <String>[];

  final tables = <String, List<Row>>{...server.tables};
  for (final MapEntry(key: table, value: rows) in server.tables.entries) {
    for (final name in _embedded) {
      final inner = [
        for (final row in rows)
          ...switch (row[name]) {
            final Row single => [single],
            final List<Object?> many => many.cast<Row>(),
            _ => const <Row>[],
          },
      ];
      if (inner.isEmpty) continue;
      tables[name] = inner;
      checks.add(
        "select is(pg_temp.links('$table', '$name'), 1, '$name in $table');",
      );
    }
  }
  for (final MapEntry(key: table, value: rows) in tables.entries) {
    checks.add(
      "select is(pg_temp.table_problem('$table', '${_columns(rows)}'), "
      "null, 'table $table');",
    );
  }

  for (final MapEntry(key: name, value: function) in server.functions.entries) {
    final required = [
      for (final parameter in function.parameters)
        if (!function.optional.contains(parameter)) parameter,
    ];
    final returns = function.returns;
    checks.add(
      "select is(pg_temp.function_problem('$name', "
      "'{${required.join(', ')}}', "
      "'{${function.optional.join(', ')}}', "
      "${returns == null ? 'null' : "'$returns'"}), null, "
      "'function $name');",
    );
    if (returns != 'rows') continue;
    final rows = [
      for (final space in [DemoHousehold.meSpace, DemoHousehold.homeSpace])
        ...function.run({
              'p_space_id': space,
              'p_month': '2026-12-01',
              'p_until': '2026-12-01',
              'p_months': 2,
              'p_token': DemoHousehold.invitationToken,
            })!
            as List<Object?>,
    ].cast<Row>();
    checks.add(
      "select is(pg_temp.result_problem('$name', '${_columns(rows)}'), "
      "null, 'result of $name');",
    );
  }

  return [
    _header.replaceFirst('PLAN', '${checks.length}'),
    ...checks,
    '',
    'select * from finish();',
    'rollback;',
    '',
  ].join('\n');
}

/// The columns of [rows]: for each, the JSON type of its values, or the
/// values themselves when they look like those of an enum.
String _columns(List<Row> rows) {
  expect(rows, isNotEmpty);
  final columns = <String, Object?>{};
  for (final name in rows.expand((row) => row.keys).toSet()) {
    if (_embedded.contains(name)) continue;
    final values = {for (final row in rows) row[name]}..remove(null);
    final types = values.map(jsonTypeOf).toSet();
    expect(types.length, lessThanOrEqualTo(1), reason: name);
    final isEnum =
        types.contains('string') &&
        values.length <= 10 &&
        values.every((value) => RegExp(r'^[a-z_]+$').hasMatch('$value'));
    columns[name] = isEnum
        ? (values.toList()..sort((a, b) => '$a'.compareTo('$b')))
        : types.firstOrNull;
  }
  return jsonEncode(columns).replaceAll("'", "''");
}

const _header = r'''
-- What the app's tests take for granted about the database.
--
-- Written by app/test/contract/app_contract_test.dart: do not edit. The app's
-- journeys run against a fake server (app/test/support/fake_supabase.dart).
-- Each function it offers must exist here, with the same parameters and kind
-- of result, and each column of its rows with the same type and values.
begin;

create extension if not exists pgtap with schema extensions;

select plan(PLAN);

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
''';
