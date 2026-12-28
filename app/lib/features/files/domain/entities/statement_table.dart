import 'package:meta/meta.dart';

/// What the cells of a column are.
enum ColumnKind {
  /// Days.
  day,

  /// Amounts.
  amount,

  /// Anything else.
  text,
}

/// A column of a file, with the name its header gives it and the first thing
/// it holds.
typedef StatementColumn = ({
  int index,
  ColumnKind kind,
  String? name,
  String example,
});

/// The rows of an account, title included, in a file that gives several one
/// after the other: from `start` to the one before `end`.
typedef AccountRows = ({String name, int start, int end});

/// The cells of a file, where its operations start, and its columns.
@immutable
final class StatementTable {
  /// Creates a table.
  const new({
    required this.rows,
    required this.start,
    required this.columns,
    this.width,
    this.accounts = const [],
  });

  /// Every row that holds something.
  final List<List<String>> rows;

  /// The first row after the title of the file and the names of its columns.
  final int start;

  /// The columns that hold something, in the order of the file.
  final List<StatementColumn> columns;

  /// How many columns have a name, unless most rows have more: one that does
  /// has its cells in the wrong columns.
  final int? width;

  /// The accounts that the file gives one after the other, if it does.
  final List<AccountRows> accounts;

  /// The columns that hold [kind].
  List<StatementColumn> of(ColumnKind kind) => [
    for (final column in columns)
      if (column.kind == kind) column,
  ];
}

/// Which column of a file tells what, counted from zero.
@immutable
final class StatementLayout {
  /// Creates a layout.
  const new({
    this.day,
    this.label,
    this.moneyOut,
    this.moneyIn,
    this.fee,
    this.counterparties = const [],
    this.direction,
    this.currency,
    this.state,
    this.balance,
    this.account,
    this.part,
    this.type,
    this.isMonthFirst = false,
    this.isReversed = false,
  });

  /// The day of the operation.
  final int? day;

  /// What the operation is.
  final int? label;

  /// The money that goes out.
  final int? moneyOut;

  /// The money that comes in; the same column as [moneyOut] when its sign or
  /// [direction] tells which way it goes.
  final int? moneyIn;

  /// What the bank takes on top of the amount.
  final int? fee;

  /// Who is on the other side: the first one that is filled.
  final List<int> counterparties;

  /// Whether the money goes out or comes in, for amounts without a sign.
  final int? direction;

  /// The currency of the amount.
  final int? currency;

  /// Whether the operation is booked.
  final int? state;

  /// The balance of the account after the operation, or now.
  final int? balance;

  /// The account of the operation, when the file holds several.
  final int? account;

  /// Which part of an operation a row is: Zeni writes a row for each category
  /// in its own exports.
  final int? part;

  /// The kind of operation, for those that nothing else tells.
  final int? type;

  /// Whether the month comes before the day, as Americans write it.
  final bool isMonthFirst;

  /// Whether what is spent is written as positive.
  final bool isReversed;

  /// Whether the money that goes out and the money that comes in have a column
  /// each.
  bool get hasTwoAmounts => moneyOut != moneyIn;

  /// What it lacks to read operations: the first of their day, their amount
  /// and their label that no column tells.
  ColumnKind? get missing => switch (this) {
    StatementLayout(day: null) => ColumnKind.day,
    StatementLayout(moneyOut: null) ||
    StatementLayout(moneyIn: null) => ColumnKind.amount,
    StatementLayout(label: null) => ColumnKind.text,
    _ => null,
  };

  /// Whether it is enough to read operations.
  bool get isComplete => missing == null;

  /// The same layout with other columns.
  StatementLayout copyWith({
    int? day,
    int? label,
    int? moneyOut,
    int? moneyIn,
    bool? isMonthFirst,
    bool? isReversed,
  }) => StatementLayout(
    day: day ?? this.day,
    label: label ?? this.label,
    moneyOut: moneyOut ?? this.moneyOut,
    moneyIn: moneyIn ?? this.moneyIn,
    fee: moneyOut == null ? fee : null,
    counterparties: counterparties,
    direction: direction,
    currency: currency,
    state: state,
    balance: balance,
    account: account,
    part: part,
    type: type,
    isMonthFirst: isMonthFirst ?? this.isMonthFirst,
    isReversed: isReversed ?? this.isReversed,
  );
}
