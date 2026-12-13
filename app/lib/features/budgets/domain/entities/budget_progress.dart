import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// Where a budget stands in its month.
enum BudgetStatus {
  /// Spending is at or below the share of the month already elapsed.
  onTrack,

  /// Spending is ahead of the share of the month elapsed, within the limit.
  ahead,

  /// Spending is over the limit.
  over,
}

/// The spending of a budget in a budget month, computed by the server
/// (`public.budget_progress`).
@immutable
final class BudgetProgress {
  /// Creates the progress of a budget.
  const new({
    required this.budgetId,
    required this.amount,
    required this.carried,
    required this.available,
    required this.spent,
    required this.rollover,
    this.categoryId,
  });

  /// The budget id, stable across months.
  final String budgetId;

  /// The category, with its subcategories; `null` for the total of the
  /// month.
  final String? categoryId;

  /// The limit set for this month.
  final Money amount;

  /// What rollover brought from the previous month (negative after an
  /// overspent month).
  final Money carried;

  /// What can be spent this month: [amount] plus [carried].
  final Money available;

  /// The net spending of the month (refunds deducted).
  final Money spent;

  /// Whether the remainder carries over to the next month.
  final bool rollover;

  /// Whether this is the budget of the month's total spending.
  bool get isTotal => categoryId == null;

  /// What is left to spend; negative when overspent.
  Money get remaining => available - spent;

  /// The share of [available] spent, for display (0 when nothing is
  /// available).
  double get spentShare =>
      available.cents <= 0 ? 0 : spent.cents / available.cents;

  /// Compares [spent] with the share of the month from [startsOn] to
  /// [endsOn] elapsed on [today] (days counted whole, today included).
  BudgetStatus status({
    required DateTime today,
    required DateTime startsOn,
    required DateTime endsOn,
  }) {
    if (spent.cents > available.cents) return BudgetStatus.over;
    final first = DateTime.utc(startsOn.year, startsOn.month, startsOn.day);
    final last = DateTime.utc(endsOn.year, endsOn.month, endsOn.day);
    final now = DateTime.utc(today.year, today.month, today.day);
    final total = last.difference(first).inDays + 1;
    final elapsed = (now.difference(first).inDays + 1).clamp(0, total);
    return spent.cents * total > available.cents * elapsed
        ? BudgetStatus.ahead
        : BudgetStatus.onTrack;
  }

  @override
  bool operator ==(Object other) =>
      other is BudgetProgress &&
      other.budgetId == budgetId &&
      other.categoryId == categoryId &&
      other.amount == amount &&
      other.carried == carried &&
      other.available == available &&
      other.spent == spent &&
      other.rollover == rollover;

  @override
  int get hashCode => Object.hash(
    budgetId,
    categoryId,
    amount,
    carried,
    available,
    spent,
    rollover,
  );

  @override
  String toString() => 'BudgetProgress($budgetId, $spent / $available)';
}
