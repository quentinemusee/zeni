import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';

/// An operation read in the file of a bank.
@immutable
final class StatementLine {
  /// Creates a line.
  const new({
    required this.number,
    required this.bookedAt,
    required this.amount,
    required this.label,
    this.counterparty,
  });

  /// The row of the file it was read in.
  final int number;

  /// Its day.
  final DateTime bookedAt;

  /// Negative for money going out.
  final Money amount;

  /// What the bank writes of it.
  final String label;

  /// The other party, when the file names it apart.
  final String? counterparty;

  /// Whether [other] is of the same day, with the same label.
  bool isLike(StatementLine other) =>
      other.bookedAt == bookedAt && other.label == label;

  /// The same operation, with [part] more.
  StatementLine plus(Money part) => StatementLine(
    number: number,
    bookedAt: bookedAt,
    amount: amount + part,
    label: label,
    counterparty: counterparty,
  );

  /// The same operation, of which the bank writes [more].
  StatementLine saying(String more) => StatementLine(
    number: number,
    bookedAt: bookedAt,
    amount: amount,
    label: '$label $more',
    counterparty: counterparty,
  );
}

/// Why a row of a file brings no operation.
enum SkipReason {
  /// It has no day: a total, a title.
  noDay,

  /// It has no amount, or an amount of zero.
  noAmount,

  /// Nothing tells what it is: the balance of the day, for some banks.
  noLabel,

  /// It only tells the balance of a day.
  balance,

  /// It is in another currency than the account.
  otherCurrency,

  /// The operation is not booked yet, or was cancelled.
  notBooked,

  /// It has more cells than the file has columns: nobody knows which is one
  /// too many.
  shifted,

  /// Its day is further ahead, or longer ago, than what the server takes.
  farDay,
}

/// A row of the file that brings no operation.
typedef SkippedRow = ({String text, SkipReason reason});

/// The balance that a file gives, at the end of a day.
typedef StatedBalance = ({Money amount, DateTime date});

/// What the file of a bank says of an account.
@immutable
final class Statement {
  /// Creates what was read of [table] with [layout].
  const new({
    required this.table,
    required this.layout,
    required this.lines,
    required this.skipped,
    this.accounts = const [],
    this.account,
    this.balance,
  });

  /// The cells of the file.
  final StatementTable table;

  /// Which column told what.
  final StatementLayout layout;

  /// The operations, in the order of the file.
  final List<StatementLine> lines;

  /// The rows that bring none.
  final List<SkippedRow> skipped;

  /// The accounts of the file, when it holds several.
  final List<String> accounts;

  /// The one the [lines] are of.
  final String? account;

  /// The balance after the last line, when the file gives it.
  final StatedBalance? balance;

  /// The first day of the operations.
  DateTime get firstDay => lines
      .map((line) => line.bookedAt)
      .reduce((a, b) => a.isBefore(b) ? a : b);

  /// The last day of the operations.
  DateTime get lastDay => lines
      .map((line) => line.bookedAt)
      .reduce((a, b) => a.isBefore(b) ? b : a);

  /// Whether nearly every operation brings money, which few accounts do: the
  /// file may write what is spent without a sign.
  bool get mostlyBringsMoney =>
      lines.length > 1 &&
      lines.where((line) => line.amount.isNegative).length * 4 < lines.length;
}
