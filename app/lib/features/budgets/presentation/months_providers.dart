import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/months_story.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'months_providers.g.dart';

/// What came in and went out each month of the last two years in the space
/// shown, from the cache; `null` until the space is synced.
@riverpod
Stream<Map<BudgetMonth, List<MonthSummary>>?> monthSummaries(Ref ref) {
  final spaceId = ref.watch(
    currentSpaceProvider.select((space) => space.value?.id),
  );
  final month = ref.watch(currentBudgetMonthProvider);
  if (spaceId == null || month == null) return Stream.value(null);
  return ref
      .watch(budgetsRepositoryProvider)
      .watchSummaries(spaceId, until: month, months: MonthsStory.fetched);
}

/// The months of the space shown side by side, in the currency of its
/// figures; `null` until synced.
@riverpod
MonthsStory? monthsStory(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final current = ref.watch(currentBudgetMonthProvider);
  final transactions = ref.watch(savedTransactionsProvider).value;
  final summaries = ref.watch(monthSummariesProvider).value;
  if (space == null ||
      current == null ||
      transactions == null ||
      summaries == null) {
    return null;
  }
  // The first currency of the latest month, as the budgets show it.
  final currency =
      summaries.values.lastOrNull?.firstOrNull?.currency ?? Currency.eur;
  return MonthsStory.of(
    summaries: {
      for (final MapEntry(key: month, value: all) in summaries.entries)
        for (final summary in all)
          if (summary.currency == currency) month: summary,
    },
    transactions: transactions.where((t) => t.amount.currency == currency),
    current: current,
    startDay: space.budgetMonthStartDay,
    currency: currency,
    spentByCategory: ref.watch(spentByCategoryProvider),
    parents: {
      for (final category in ref.watch(categoriesByIdProvider).values)
        category.id: ?category.parentId,
    },
    uncategorized: ref.watch(uncategorizedIdsProvider)[space.id],
  );
}
