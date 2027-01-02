import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/budgets/domain/entities/month_shares.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'month_shares_providers.g.dart';

/// Where the month shown went in the space shown, in the currency it is
/// told in: amounts of two currencies are never added up. `null` until
/// synced.
@riverpod
MonthShares? monthShares(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final transactions = ref.watch(savedTransactionsProvider).value;
  final month = ref.watch(budgetOverviewProvider).value?.month;
  if (space == null || transactions == null || month == null) return null;
  final currency = ref.watch(shownMonthCurrencyProvider);
  return MonthShares.of(
    transactions.where((t) => t.amount.currency == currency),
    month: month,
    startDay: space.budgetMonthStartDay,
    spentByCategory: ref.watch(spentByCategoryProvider),
    parents: {
      for (final category in ref.watch(categoriesByIdProvider).values)
        category.id: ?category.parentId,
    },
  );
}
