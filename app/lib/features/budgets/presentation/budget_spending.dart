import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/spending_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'budget_spending.g.dart';

/// What a budget limits: a category, or every expense when it is `null`.
typedef BudgetSubject = ({String? categoryId});

/// What [budgetId] limits, remembered while its page is open: the month
/// shown may not be in the cache yet, or be older than the budget. `null`
/// until a month tells it.
@riverpod
class SubjectOfBudget extends _$SubjectOfBudget {
  @override
  BudgetSubject? build(String budgetId) {
    BudgetSubject? find(BudgetOverview? overview) {
      final budget = overview?.budgets
          .where((budget) => budget.budgetId == budgetId)
          .firstOrNull;
      return budget == null ? null : (categoryId: budget.categoryId);
    }

    for (final overview in [
      budgetOverviewProvider,
      currentBudgetOverviewProvider,
    ]) {
      ref.listen(overview, (_, next) => state ??= find(next.value));
    }
    return find(ref.read(budgetOverviewProvider).value) ??
        find(ref.read(currentBudgetOverviewProvider).value);
  }
}

/// What was spent in [categoryId] (everything when `null`), in [currency],
/// each budget month up to the current one, oldest first: those of a year, or
/// since the one shown when it is older.
@riverpod
List<SpendingMonth> spendingMonths(
  Ref ref,
  String? categoryId,
  Currency currency,
) {
  final last = ref.watch(currentBudgetMonthProvider);
  final startDay = ref.watch(currentSpaceProvider).value?.budgetMonthStartDay;
  if (last == null || startDay == null) return const [];
  final shown = ref.watch(shownBudgetMonthProvider) ?? last;
  final spent = ref.watch(spentCentsProvider(currency));
  return SpendingMonth.series(
    ref.watch(savedTransactionsProvider).value ?? const [],
    spentCents: (transaction) => spent(transaction, categoryId: categoryId),
    last: last,
    startDay: startDay,
    count: max(12, last.monthsAfter(shown) + 1),
  );
}
