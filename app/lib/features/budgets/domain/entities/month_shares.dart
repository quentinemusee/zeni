import 'package:meta/meta.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What a main category weighs in a month.
@immutable
final class MonthShare {
  /// Creates a share.
  const new({
    required this.categoryId,
    required this.cents,
    required this.percent,
  });

  /// The main category.
  final String categoryId;

  /// What was spent in it and in its subcategories, refunds deducted, in
  /// cents.
  final int cents;

  /// Its part of the spending, in whole percents.
  final int percent;
}

/// Where the money of a budget month went, one main category at a time.
///
/// The totals of a month come from the server; what is here only shows and
/// decides nothing.
@immutable
final class MonthShares {
  /// Creates the shares of [month].
  const new({required this.month, this.cents = 0, this.shares = const []});

  /// Tells where [month] went from the [transactions] of its space, where
  /// each adds to the categories what [spentByCategory] says, in cents.
  ///
  /// The [parents] are the main categories of the subcategories: a main one
  /// counts what its subcategories spend. A category that got back more than
  /// it spent weighs nothing.
  factory of(
    Iterable<AccountTransaction> transactions, {
    required BudgetMonth month,
    required int startDay,
    required Map<String, int> Function(AccountTransaction transaction)
    spentByCategory,
    Map<String, String> parents = const {},
  }) {
    final totals = <String, int>{};
    for (final transaction in transactions) {
      final its = BudgetMonth.containing(
        transaction.bookedAt,
        startDay: startDay,
      );
      if (its != month) continue;
      for (final MapEntry(key: id, value: cents) in spentByCategory(
        transaction,
      ).entries) {
        final main = parents[id] ?? id;
        totals[main] = (totals[main] ?? 0) + cents;
      }
    }
    totals.removeWhere((_, cents) => cents <= 0);
    final all = totals.values.fold(0, (sum, cents) => sum + cents);
    final shares =
        [
          for (final MapEntry(key: id, value: cents) in totals.entries)
            MonthShare(
              categoryId: id,
              cents: cents,
              percent: (100 * cents / all).round(),
            ),
        ]..sort((a, b) {
          final bySize = b.cents.compareTo(a.cents);
          return bySize != 0 ? bySize : a.categoryId.compareTo(b.categoryId);
        });
    return MonthShares(month: month, cents: all, shares: shares);
  }

  /// The month.
  final BudgetMonth month;

  /// What the [shares] add up to, in cents.
  final int cents;

  /// The main categories where something was spent, the heaviest first.
  final List<MonthShare> shares;
}
