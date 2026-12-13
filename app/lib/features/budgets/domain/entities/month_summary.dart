import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// The money that came in, went out and was put aside in a budget month,
/// in one currency, computed by the server (`public.month_summary`).
@immutable
final class MonthSummary {
  /// Creates a summary; the three amounts share one currency.
  const new({required this.income, required this.spent, required this.saved});

  /// Income, including unsorted credits.
  final Money income;

  /// Net spending, including unsorted debits.
  final Money spent;

  /// Net amount moved to savings.
  final Money saved;

  /// The currency of the amounts.
  Currency get currency => spent.currency;

  @override
  bool operator ==(Object other) =>
      other is MonthSummary &&
      other.income == income &&
      other.spent == spent &&
      other.saved == saved;

  @override
  int get hashCode => Object.hash(income, spent, saved);

  @override
  String toString() => 'MonthSummary($income, $spent, $saved)';
}
