import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/entities/written_values.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// Finds what the [rows] of a file say: where its operations start, its
/// columns, and what each tells. `null` when no row has a day.
///
/// The names of the columns help when the file gives them, and what they hold
/// decides. [today] tells days from months, and [currency] which of several
/// amounts is the one of the account.
(StatementTable, StatementLayout)? findLayout(
  List<List<String>> rows, {
  required DateTime today,
  required String currency,
}) {
  final named = _namedHeader(rows);
  final day = _dayColumn(rows, named);
  if (day == null) return null;
  final first = rows.indexWhere(
    (row) => readDay(cellOf(row, day)) != null,
    named ?? 0,
  );
  final header = named ?? _headerAbove(rows, first);
  final data = <List<String>>[];
  final days = <WrittenDay>[];
  for (final row in rows.skip(first)) {
    if (readDay(cellOf(row, day)) case final written?) {
      data.add(row);
      days.add(written);
    }
  }
  final columns = [
    for (var index = 0; index < _widthOf(rows); index++)
      _Column(
        index,
        name: header == null ? '' : cellOf(rows[header], index),
        cells: [for (final row in data) cellOf(row, index)],
      ),
  ];
  return (
    StatementTable(
      rows: rows,
      start: named == null ? first : named + 1,
      columns: [
        for (final column in columns)
          if (column.filled.isNotEmpty)
            (
              index: column.index,
              kind: column.kind,
              name: column.name.isEmpty ? null : column.name,
              example: column.filled.first,
            ),
      ],
    ),
    _layoutOf(
      columns,
      day: day,
      isMonthFirst: _isMonthFirst(days, today),
      currency: currency,
    ),
  );
}

/// The cell of [row] in a [column], empty when the row stops before it.
String cellOf(List<String> row, int? column) =>
    column == null || column >= row.length ? '' : row[column];

/// Whether the money goes out, by the word or the sign a file writes for it,
/// folded.
const Map<String, bool> goesOutBySign = {
  'd': true, 'debit': true, 'dbit': true, 'out': true, '-': true, //
  'c': false, 'credit': false, 'crdt': false, 'in': false, '+': false,
};

/// The most accounts of the user a file may hold: beyond, its accounts are
/// those of the other parties.
const _mostAccounts = 20;

/// The most rows before the names of the columns.
const _longestTitle = 60;

/// Enough rows to tell what the columns of a file are, however long it is.
const _enough = 300;

/// What the name of a column says it holds.
enum _Role {
  day,
  balance,
  currency,
  state,
  counterparty,
  account,
  amount,
  moneyOut,
  moneyIn,
  label,
  note,
  part,

  /// Something the app has no use for, that may look like the others.
  other,
}

/// The names banks give their columns, in French and in English, folded: the
/// first that matches wins.
final List<(_Role, RegExp)> _names = [
  (_Role.day, RegExp('date|jour')),
  (_Role.balance, RegExp('solde|balance')),
  (
    _Role.other,
    RegExp(
      'foreign|origin|exchange|franc|frais|fee|commission|rate|taux|type'
      '|categor|interbancaire',
    ),
  ),
  (_Role.currency, RegExp(r'^(devise|currency|monnaie)$')),
  (_Role.state, RegExp(r'^(state|status|statut|etat)$')),
  (
    _Role.counterparty,
    RegExp(
      '^(payee|payer|partner|merchant|counterparty|tiers|beneficiaire'
      r'|contrepartie|commercant|emetteur)( name)?$',
    ),
  ),
  (
    _Role.other,
    RegExp(
      'payee|payer|partner|counterparty|tiers|beneficiaire|emetteur'
      r'|^account number$',
    ),
  ),
  (_Role.account, RegExp('compte|account|iban')),
  (_Role.amount, RegExp('debit.*credit|credit.*debit')),
  (_Role.moneyOut, RegExp('debit|sortie|depense|paid out|money out')),
  (_Role.moneyIn, RegExp('credit|entree|recette|paid in|money in')),
  (_Role.amount, RegExp(r'montant|amount|somme|^net$')),
  (_Role.label, RegExp('libelle|label|description|detail|intitule')),
  (
    _Role.note,
    RegExp('motif|nature|reference|communication|operation|transaction'),
  ),
  (_Role.part, RegExp(r'^(partie|part)$')),
];

_Role? _roleOf(String name) {
  final folded = foldText(name);
  for (final (role, pattern) in _names) {
    if (pattern.hasMatch(folded)) return role;
  }
  return null;
}

int _widthOf(List<List<String>> rows) =>
    rows.fold(0, (most, row) => row.length > most ? row.length : most);

/// The row that names a day and an amount.
int? _namedHeader(List<List<String>> rows) {
  for (final (index, row) in rows.take(_longestTitle).indexed) {
    final roles = {for (final cell in row) _roleOf(cell)};
    if (roles.contains(_Role.day) &&
        roles.intersection({
          _Role.amount,
          _Role.moneyOut,
          _Role.moneyIn,
        }).isNotEmpty &&
        !row.any((cell) => readDay(cell) != null)) {
      return index;
    }
  }
  return null;
}

/// The row above [first] when it can only name columns.
int? _headerAbove(List<List<String>> rows, int first) {
  if (first == 0) return null;
  final cells = rows[first - 1].where((cell) => cell.isNotEmpty);
  return cells.length > 1 &&
          !cells.any((cell) => readDay(cell) != null || isPreciseAmount(cell))
      ? first - 1
      : null;
}

final _booked = RegExp('compta|book|post|completed|de fin');
final _valued = RegExp('val');

/// The column that holds the days, by its name when several do: the day an
/// operation is booked first, and the one it counts from last.
int? _dayColumn(List<List<String>> rows, int? header) {
  final counts = <int, int>{};
  for (final row in rows.skip(header ?? 0).take(_longestTitle + _enough)) {
    for (final (column, cell) in row.indexed) {
      if (readDay(cell) != null) {
        counts.update(column, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  if (counts.isEmpty) return null;
  final most = counts.values.reduce((a, b) => a > b ? a : b);
  int rankOf(int column) {
    final name = header == null ? '' : foldText(cellOf(rows[header], column));
    if (_booked.hasMatch(name)) return 0;
    return _valued.hasMatch(name) ? 2 : 1;
  }

  return ([
        for (final MapEntry(key: column, value: count) in counts.entries)
          if (count * 2 >= most) column,
      ]..sort((a, b) {
        final byName = rankOf(a).compareTo(rankOf(b));
        return byName == 0 ? a.compareTo(b) : byName;
      }))
      .first;
}

/// A column while its role is looked for.
final class _Column {
  new(this.index, {required this.name, required this.cells});

  final int index;
  final String name;

  /// What it holds in each row that has a day.
  final List<String> cells;

  late final _Role? role = _roleOf(name);
  late final List<String> filled = [
    for (final cell in cells)
      if (cell.isNotEmpty) cell,
  ];
  late final Set<String> values = filled.toSet();
  late final int length = filled.fold(0, (sum, cell) => sum + cell.length);

  /// The amounts of the first rows.
  late final List<int?> amounts = [
    for (final cell in cells.take(_enough)) readAmount(cell),
  ];

  bool get isFull => filled.length == cells.length;

  late final ColumnKind kind = filled.isEmpty
      ? ColumnKind.text
      : _shareOf((cell) => readDay(cell) != null) > 0.5
      ? ColumnKind.day
      : _shareOf((cell) => readAmount(cell) != null) > 0.5
      ? ColumnKind.amount
      : ColumnKind.text;

  /// Whether its numbers can only be amounts.
  bool get isMoney =>
      kind == ColumnKind.amount &&
      (_shareOf(isPreciseAmount) > 0.5 || bringsAndTakes);

  bool get bringsAndTakes => amounts.any((amount) => (amount ?? 0) < 0);

  /// How many of its amounts move money.
  int get movements => amounts.where((amount) => (amount ?? 0) != 0).length;

  /// How many of the first cells that hold something pass [test], over one.
  double _shareOf(bool Function(String cell) test) {
    final first = filled.take(_enough);
    return first.where(test).length / first.length;
  }
}

StatementLayout _layoutOf(
  List<_Column> columns, {
  required int day,
  required bool isMonthFirst,
  required String currency,
}) {
  final money = _money(columns, currency);
  final texts = [
    for (final column in columns)
      if (column.kind == ColumnKind.text && column.filled.isNotEmpty) column,
  ];
  final single = money != null && money.out == money.into ? money.out : null;
  final direction = single == null || single.bringsAndTakes
      ? null
      : texts
            .where(
              (column) =>
                  column.isFull &&
                  column.values.every(
                    (value) => goesOutBySign.containsKey(foldText(value)),
                  ),
            )
            .firstOrNull;
  final counterparties = _withRole(texts, _Role.counterparty);
  final balance = columns
      .where((column) => column.role == _Role.balance)
      .where((column) => column.kind == ColumnKind.amount)
      .firstOrNull;
  return StatementLayout(
    day: day,
    label: _label(texts, except: direction)?.index,
    moneyOut: money?.out.index,
    moneyIn: money?.into.index,
    counterparties: [for (final column in counterparties) column.index],
    direction: direction?.index,
    currency: _withRole(texts, _Role.currency).firstOrNull?.index,
    state: _withRole(texts, _Role.state).firstOrNull?.index,
    balance: (balance ?? money?.balance)?.index,
    account: _account(columns)?.index,
    part: _withRole(texts, _Role.part)
        .where(
          (column) => column.values.every((cell) => readPart(cell) != null),
        )
        .firstOrNull
        ?.index,
    isMonthFirst: isMonthFirst,
  );
}

Iterable<_Column> _withRole(Iterable<_Column> columns, _Role role) =>
    columns.where((column) => column.role == role);

/// Where the money that goes out and the money that comes in are, and the
/// balance they make when no name tells it.
({_Column out, _Column into, _Column? balance})? _money(
  List<_Column> columns,
  String currency,
) {
  _Column? amountOf(_Role role) => _withRole(columns, role)
      .where(
        (column) => column.kind == ColumnKind.amount || column.filled.isEmpty,
      )
      .firstOrNull;
  final out = amountOf(_Role.moneyOut);
  final into = amountOf(_Role.moneyIn);
  if (out != null && into != null) return (out: out, into: into, balance: null);

  final named = [
    for (final column in _withRole(columns, _Role.amount))
      if (column.kind == ColumnKind.amount) column,
  ];
  final own = named.where(
    (column) => column.name.toUpperCase().contains(currency),
  );
  if (named.isNotEmpty) {
    final amount = (own.isEmpty ? named : own).reduce(
      (a, b) => b.movements > a.movements ? b : a,
    );
    return (out: amount, into: amount, balance: null);
  }

  const elsewhere = {_Role.balance, _Role.other, _Role.account};
  final found = [
    for (final column in columns)
      if (column.isMoney && !elsewhere.contains(column.role)) column,
  ];
  for (final column in found) {
    for (final next in found.skipWhile((other) => other != column).skip(1)) {
      if (_shareRows(column, next)) {
        return next.bringsAndTakes && !column.bringsAndTakes
            ? (out: next, into: column, balance: null)
            : (out: column, into: next, balance: null);
      }
      if (_isBalanceOf(column, next)) {
        return (out: column, into: column, balance: next);
      }
      if (_isBalanceOf(next, column)) {
        return (out: next, into: next, balance: column);
      }
    }
  }
  return found.isEmpty
      ? null
      : (out: found.first, into: found.first, balance: null);
}

/// Whether each row has its amount in one of [a] and [b], and only one.
bool _shareRows(_Column a, _Column b) {
  for (var row = 0; row < a.amounts.length; row++) {
    if (((a.amounts[row] ?? 0) == 0) == ((b.amounts[row] ?? 0) == 0)) {
      return false;
    }
  }
  return true;
}

/// Whether [balance] moves by each [amount], whichever way the file goes.
bool _isBalanceOf(_Column amount, _Column balance) {
  final moves = amount.amounts;
  final levels = balance.amounts;
  bool follows(int from, int to) =>
      levels[from] != null &&
      levels[to] != null &&
      moves[to] != null &&
      levels[to]! - levels[from]! == moves[to];
  final last = moves.length - 1;
  return last > 0 &&
      ([for (var row = 0; row < last; row++) follows(row, row + 1)]
              .every((follows) => follows) ||
          [for (var row = 0; row < last; row++) follows(row + 1, row)]
              .every((follows) => follows));
}

/// The column that says the most of what the operations are.
_Column? _label(List<_Column> texts, {_Column? except}) {
  _Column? longest(Iterable<_Column> columns) => columns.isEmpty
      ? null
      : columns.reduce((a, b) => b.length > a.length ? b : a);
  return longest(_withRole(texts, _Role.label)) ??
      longest(_withRole(texts, _Role.note)) ??
      longest(
        texts.where((column) => column.role == null && column != except),
      ) ??
      longest(_withRole(texts, _Role.counterparty));
}

/// The column that tells the accounts of the user apart, when the file holds
/// several: their names rather than their numbers.
_Column? _account(List<_Column> columns) {
  final found = [
    for (final column in _withRole(columns, _Role.account))
      if (column.isFull &&
          column.values.length > 1 &&
          column.values.length <= _mostAccounts)
        column,
  ];
  return found.isEmpty
      ? null
      : found.reduce(
          (a, b) =>
              b.values.length > a.values.length ||
                  b.values.length == a.values.length &&
                      a.kind == ColumnKind.amount
              ? b
              : a,
        );
}

/// Operations may be announced some weeks before their day.
const _announced = Duration(days: 40);

/// Whether the [days] only make sense as Americans write them.
bool _isMonthFirst(List<WrittenDay> days, DateTime today) {
  final DateTime(:year, :month, :day) = today.add(_announced);
  final last = (year * 100 + month) * 100 + day;
  bool fits({required bool isMonthFirst}) => days.every((day) {
    final number = calendarDay(day, isMonthFirst: isMonthFirst);
    return number != null && number <= last;
  });
  return !fits(isMonthFirst: false) && fits(isMonthFirst: true);
}
