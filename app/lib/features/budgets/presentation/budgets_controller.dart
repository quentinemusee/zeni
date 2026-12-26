import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'budgets_controller.g.dart';

/// Runs the budget actions on the space shown; errors carry a `Failure`.
@riverpod
class BudgetsController extends _$BudgetsController {
  @override
  FutureOr<void> build() {}

  Future<bool> _run(
    BudgetMonth? month,
    Future<Result<void, Failure>> Function(String spaceId, BudgetMonth month)
    action,
  ) async {
    final space = ref.read(currentSpaceProvider).value;
    if (space == null || month == null) return false;
    state = const AsyncLoading();
    final result = await action(space.id, month);
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }

  /// Runs a change. It applies from the current month on: that is the month
  /// to show next, when another one is on screen.
  Future<bool> _change(
    Future<Result<void, Failure>> Function(String spaceId, BudgetMonth month)
    action,
  ) async {
    final offset = ref.read(budgetMonthOffsetProvider.notifier);
    final done = await _run(ref.read(currentBudgetMonthProvider), action);
    if (done) offset.reset();
    if (done && ref.mounted) refreshRequests(ref);
    return done;
  }

  /// Fetches the month shown.
  Future<bool> refresh() => _run(
    ref.read(shownBudgetMonthProvider),
    (spaceId, month) =>
        ref.read(budgetsRepositoryProvider).refresh(spaceId, month),
  );

  /// Sets the budget of [categoryId] (`null`: the month's total).
  Future<bool> setBudget({
    required String? categoryId,
    required Money amount,
    required bool rollover,
  }) => _change(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .setBudget(
          spaceId: spaceId,
          month: month,
          categoryId: categoryId,
          amount: amount,
          rollover: rollover,
        ),
  );

  /// Ends a budget.
  Future<bool> deleteBudget(String budgetId) => _change(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .deleteBudget(spaceId: spaceId, month: month, budgetId: budgetId),
  );

  /// Sets the amount to put aside every month.
  Future<bool> setMonthlySavingsGoal(Money target) => _change(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .setMonthlySavingsGoal(spaceId: spaceId, month: month, target: target),
  );

  /// Creates or updates a project.
  Future<bool> saveProject({
    required String name,
    required Money target,
    required DateTime dueOn,
    required String? accountId,
    required Money saved,
    String? projectId,
  }) => _change(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .saveProject(
          spaceId: spaceId,
          month: month,
          name: name,
          target: target,
          dueOn: dueOn,
          accountId: accountId,
          saved: saved,
          projectId: projectId,
        ),
  );

  /// Deletes the monthly goal or a project.
  Future<bool> deleteSavingsGoal(String goalId) => _change(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .deleteSavingsGoal(spaceId: spaceId, month: month, goalId: goalId),
  );

  /// Starts the budget months on [day].
  Future<bool> setMonthStartDay(int day) async {
    final totals = ref.read(totalsRefresherProvider.notifier);
    final done = await _run(
      ref.read(currentBudgetMonthProvider),
      (spaceId, _) =>
          ref.read(budgetChangesProvider).setMonthStartDay(spaceId, day),
    );
    // Every month has other bounds now.
    if (done) await totals.now();
    return done;
  }
}
