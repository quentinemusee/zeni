import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/usecases/budget_changes.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'budgets_providers.g.dart';

/// How many budget months away from the current one the budget screens show.
@Riverpod(keepAlive: true)
class BudgetMonthOffset extends _$BudgetMonthOffset {
  @override
  int build() {
    // Another space opens on its current month.
    ref.watch(currentSpaceProvider.select((space) => space.value?.id));
    return 0;
  }

  /// Shows the previous month.
  void previous() => state--;

  /// Shows the next month.
  void next() => state++;

  /// Comes back to the current month.
  void reset() => state = 0;

  /// Shows [month].
  void show(BudgetMonth month) {
    final current = ref.read(currentBudgetMonthProvider);
    if (current != null) state = month.monthsAfter(current);
  }
}

/// The budget month of the personal space today, `null` until synced.
@Riverpod(keepAlive: true)
BudgetMonth? currentBudgetMonth(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return null;
  return BudgetMonth.containing(
    ref.watch(clockProvider),
    startDay: space.budgetMonthStartDay,
  );
}

/// The budget month shown, `null` until the space is synced.
@Riverpod(keepAlive: true)
BudgetMonth? shownBudgetMonth(Ref ref) {
  var month = ref.watch(currentBudgetMonthProvider);
  if (month == null) return null;
  final offset = ref.watch(budgetMonthOffsetProvider);
  for (var i = 0; i < offset.abs(); i++) {
    month = offset < 0 ? month!.previous : month!.next;
  }
  return month;
}

/// The cached overview of the month shown in the personal space.
@riverpod
Stream<BudgetOverview?> budgetOverview(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final month = ref.watch(shownBudgetMonthProvider);
  if (space == null || month == null) return Stream.value(null);
  return ref.watch(budgetsRepositoryProvider).watchOverview(space.id, month);
}

/// The overview of the current month, whatever month the budgets show.
@riverpod
Stream<BudgetOverview?> currentBudgetOverview(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final month = ref.watch(currentBudgetMonthProvider);
  if (space == null || month == null) return Stream.value(null);
  return ref.watch(budgetsRepositoryProvider).watchOverview(space.id, month);
}

@riverpod
BudgetChanges budgetChanges(Ref ref) => BudgetChanges(
  ref.watch(budgetsRepositoryProvider),
  ref.watch(spacesRepositoryProvider),
);
