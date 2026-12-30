import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/budgets/presentation/budget_spending.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'month_recap_providers.g.dart';

/// [month] against the ones before it, in the space shown and in [currency]:
/// amounts of two currencies are never compared. `null` until synced.
@riverpod
MonthRecap? monthAgainstOthers(Ref ref, BudgetMonth month, Currency currency) {
  final space = ref.watch(currentSpaceProvider).value;
  final transactions = ref.watch(savedTransactionsProvider).value;
  if (space == null || transactions == null) return null;
  return MonthRecap.of(
    transactions.where((t) => t.amount.currency == currency),
    month: month,
    startDay: space.budgetMonthStartDay,
    spentByCategory: ref.watch(spentByCategoryProvider),
    parents: {
      for (final category in ref.watch(categoriesByIdProvider).values)
        category.id: ?category.parentId,
    },
    uncategorized: ref.watch(uncategorizedIdsProvider)[space.id],
  );
}

/// How the month shown went, in the currency it is told in; `null` until it
/// is over, or when it has no figures.
@riverpod
MonthRecap? monthRecap(Ref ref) {
  final overview = ref.watch(budgetOverviewProvider).value;
  final current = ref.watch(currentBudgetMonthProvider);
  final currency = ref.watch(shownMonthCurrencyProvider);
  return overview == null ||
          current == null ||
          overview.month.compareTo(current) >= 0 ||
          overview.summaryIn(currency) == null
      ? null
      : ref.watch(monthAgainstOthersProvider(overview.month, currency));
}

/// How many transactions of [month] are still to sort.
@riverpod
int toSortInMonth(Ref ref, BudgetMonth month) {
  final startDay = ref.watch(currentSpaceProvider).value?.budgetMonthStartDay;
  return startDay == null
      ? 0
      : ref
            .watch(transactionsToSortProvider)
            .where(
              (transaction) =>
                  BudgetMonth.containing(
                    transaction.bookedAt,
                    startDay: startDay,
                  ) ==
                  month,
            )
            .length;
}

/// Whether the user has seen how [month] went in the space [spaceId].
@riverpod
class MonthSeen extends _$MonthSeen {
  String get _key => 'month_seen_${spaceId}_${month.year}_${month.month}';

  @override
  Future<bool> build(String spaceId, BudgetMonth month) =>
      ref.watch(localFlagsProvider).read(_key);

  /// Remembers it, on this phone.
  void see() {
    if (state.value ?? false) return;
    state = const AsyncData(true);
    unawaited(ref.read(localFlagsProvider).write(_key, value: true));
  }
}

/// The month that ended lately in the space shown, as long as nobody has
/// looked at how it went on this phone; `null` once it is old news.
@riverpod
BudgetMonth? endedMonth(Ref ref) {
  const recent = Duration(days: 7);
  final overview = ref.watch(currentBudgetOverviewProvider).value;
  if (overview == null ||
      ref.watch(clockProvider).difference(overview.startsOn) >= recent) {
    return null;
  }
  // Whoever does not want to be told is not told here either.
  final alerts = ref.watch(alertSettingsProvider).value;
  if (alerts != null && !alerts.tells(AlertKind.months)) return null;

  final ended = overview.month.previous;
  final spending = ref
      .watch(spendingMonthsProvider(null, ref.watch(mainCurrencyProvider)))
      .where((spending) => spending.month == ended)
      .firstOrNull;
  if (spending == null || spending.transactions.isEmpty) return null;
  final seen = ref.watch(monthSeenProvider(overview.spaceId, ended)).value;
  return seen ?? true ? null : ended;
}
