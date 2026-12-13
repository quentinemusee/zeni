import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// A debit or credit seen once in each of the last three budget months,
/// computed by the server (`public.recurring_series`).
@immutable
final class RecurringSeries {
  /// Creates a series.
  const new({
    required this.signature,
    required this.accountId,
    required this.amount,
    required this.lastBookedOn,
    required this.nextDueOn,
    required this.expected,
  });

  /// The merchant signature shared by its transactions.
  final String signature;

  /// The account of its latest transaction.
  final String accountId;

  /// The amount of its latest transaction (negative for a debit).
  final Money amount;

  /// When its latest transaction was booked.
  final DateTime lastBookedOn;

  /// One month after [lastBookedOn].
  final DateTime nextDueOn;

  /// Whether it is still expected this budget month.
  final bool expected;

  /// Whether money goes out.
  bool get isDebit => amount.isNegative;
}
