import 'dart:convert';

import 'package:http/http.dart' as http;

/// A row as PostgREST returns it.
typedef Row = Map<String, Object?>;

/// The errors PostgREST answers with, as the app sees them.
class FakePostgrestError implements Exception {
  const new(this.code, this.message, {this.status = 400});

  /// RLS or a privilege refuses the call.
  const new forbidden() : this('42501', 'permission denied', status: 403);

  /// A value the function rejects.
  const new invalid(String message) : this('22023', message);

  final String code;
  final String message;
  final int status;

  Row toJson() => {
    'code': code,
    'message': message,
    'details': null,
    'hint': null,
  };
}

/// The JSON type of [value]; null when it is.
String? jsonTypeOf(Object? value) => switch (value) {
  null => null,
  num() => 'number',
  bool() => 'boolean',
  String() => 'string',
  List() => 'array',
  _ => 'object',
};

/// Answers `GET /rest/v1/<table>?...` from [rows]: the filters, order, range
/// and projection the app uses. Anything else fails loudly, so that a test
/// never passes on a query the fake did not understand.
List<Row> queryRows(List<Row> rows, Map<String, String> parameters) {
  var result = [...rows];
  var offset = 0;
  int? limit;
  List<String>? columns;
  for (final MapEntry(:key, :value) in parameters.entries) {
    switch (key) {
      case 'select':
        columns = _splitTopLevel(value);
      case 'order':
        result = _ordered(result, value);
      case 'offset':
        offset = int.parse(value);
      case 'limit':
        limit = int.parse(value);
      default:
        result = [
          for (final row in result)
            if (_matches(row, key, value)) row,
        ];
    }
  }
  final page = result.skip(offset).take(limit ?? result.length);
  return [for (final row in page) _project(row, columns)];
}

Row _project(Row row, List<String>? columns) {
  if (columns == null || columns.contains('*')) return row;
  return {
    for (final column in columns)
      if (column.contains('('))
        ..._embed(row, column)
      else
        ..._pick(row, column),
  };
}

Row _pick(Row row, String column) {
  if (!row.containsKey(column)) {
    throw FakePostgrestError('42703', 'column $column does not exist');
  }
  return {column: row[column]};
}

/// `table(a, b)`: an embedded row or list of rows, already in the row.
Row _embed(Row row, String column) {
  final open = column.indexOf('(');
  final name = column.substring(0, open);
  final inner = _splitTopLevel(column.substring(open + 1, column.length - 1));
  final value = _pick(row, name)[name];
  return {
    name: switch (value) {
      final Map<String, Object?> single => _project(single, inner),
      final List<Object?> many => [
        for (final item in many) _project(item! as Row, inner),
      ],
      _ => null,
    },
  };
}

List<String> _splitTopLevel(String text) {
  final parts = <String>[];
  final buffer = StringBuffer();
  var depth = 0;
  for (final char in text.split('')) {
    if (char == ',' && depth == 0) {
      parts.add(buffer.toString().trim());
      buffer.clear();
      continue;
    }
    if (char == '(') depth++;
    if (char == ')') depth--;
    buffer.write(char);
  }
  if (buffer.isNotEmpty) parts.add(buffer.toString().trim());
  return parts;
}

List<Row> _ordered(List<Row> rows, String order) {
  final [column, direction, ...] = [...order.split('.'), 'asc'];
  final sign = direction == 'desc' ? -1 : 1;
  return [...rows]..sort((a, b) {
    final left = _pick(a, column)[column];
    final right = _pick(b, column)[column];
    return sign * '$left'.compareTo('$right');
  });
}

bool _matches(Row row, String column, String filter) {
  final value = _pick(row, column)[column];
  final dot = filter.indexOf('.');
  final operator = filter.substring(0, dot);
  final operand = filter.substring(dot + 1);
  return switch (operator) {
    'eq' => '$value' == operand,
    'neq' => '$value' != operand,
    'is' => operand == 'null' ? value == null : '$value' == operand,
    'not' => !_matches(row, column, operand),
    'in' => [
      for (final item in operand.substring(1, operand.length - 1).split(','))
        item.replaceAll('"', ''),
    ].contains('$value'),
    _ => throw FakePostgrestError('PGRST100', 'unsupported filter $filter'),
  };
}

/// A JSON response, as the gateway sends it.
http.Response jsonResponse(
  Object? body, {
  required http.BaseRequest request,
  int status = 200,
}) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
  request: request,
);
