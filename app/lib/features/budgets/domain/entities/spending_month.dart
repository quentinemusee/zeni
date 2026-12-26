import 'dart:math';

import 'package:meta/meta.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What was spent in a budget month, and the transactions it is made of.
///
/// The total of a budget comes from the server; this tells what is behind
/// it, by the same rules, for the months it is compared with.
@immutable
final class SpendingMonth {
  /// Creates the spending of [month].
  const new({
    required this.month,
    required this.cents,
    required this.transactions,
  });

  /// The budget month.
  final BudgetMonth month;

  /// What was spent, refunds deducted, in cents.
  final int cents;

  /// The transactions that count, in the order they were given.
  final List<AccountTransaction> transactions;

  /// The spending of the [count] budget months up to [last], oldest first,
  /// where each transaction adds what [spentCents] says; the months before
  /// the first one are left out, except [last].
  static List<SpendingMonth> series(
    Iterable<AccountTransaction> transactions, {
    required int Function(AccountTransaction transaction) spentCents,
    required BudgetMonth last,
    required int startDay,
    int count = 12,
  }) {
    final byMonth = <BudgetMonth, List<AccountTransaction>>{};
    final totals = <BudgetMonth, int>{};
    for (final transaction in transactions) {
      final cents = spentCents(transaction);
      if (cents == 0) continue;
      final month = BudgetMonth.containing(
        transaction.bookedAt,
        startDay: startDay,
      );
      (byMonth[month] ??= []).add(transaction);
      totals[month] = (totals[month] ?? 0) + cents;
    }
    final first = byMonth.keys.fold(
      last,
      (first, month) => month.compareTo(first) < 0 ? month : first,
    );
    final length = min(count, last.monthsAfter(first) + 1);
    final months = <SpendingMonth>[];
    for (var month = last; months.length < length; month = month.previous) {
      months.add(
        SpendingMonth(
          month: month,
          cents: totals[month] ?? 0,
          transactions: byMonth[month] ?? const [],
        ),
      );
    }
    return months.reversed.toList();
  }

  /// What the last [count] whole months of [series] cost on average, in
  /// cents: the month going on, the last one, says nothing yet. `null` when
  /// nothing was spent.
  static int? usual(List<SpendingMonth> series, {int count = 3}) {
    if (series.length < 2) return null;
    final whole = series.sublist(
      max(0, series.length - 1 - count),
      series.length - 1,
    );
    final total = whole.fold(0, (sum, month) => sum + month.cents);
    return total <= 0 ? null : (total / whole.length).round();
  }
}
