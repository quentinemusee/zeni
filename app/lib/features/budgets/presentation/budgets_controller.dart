import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'budgets_controller.g.dart';

/// Runs the budget actions on the personal space and the month shown;
/// errors carry a `Failure`.
@riverpod
class BudgetsController extends _$BudgetsController {
  @override
  FutureOr<void> build() {}

  ({String spaceId, BudgetMonth month})? get _target {
    final space = ref.read(personalSpaceProvider).value;
    final month = ref.read(shownBudgetMonthProvider);
    if (space == null || month == null) return null;
    return (spaceId: space.id, month: month);
  }

  Future<bool> _run(
    Future<Result<void, Failure>> Function(String spaceId, BudgetMonth month)
    action,
  ) async {
    final target = _target;
    if (target == null) return false;
    state = const AsyncLoading();
    final result = await action(target.spaceId, target.month);
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }

  /// Fetches the month shown.
  Future<bool> refresh() => _run(
    (spaceId, month) =>
        ref.read(budgetsRepositoryProvider).refresh(spaceId, month),
  );

  /// Sets the budget of [categoryId] (`null`: the month's total).
  Future<bool> setBudget({
    required String? categoryId,
    required Money amount,
    required bool rollover,
  }) => _run(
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
  Future<bool> deleteBudget(String budgetId) => _run(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .deleteBudget(spaceId: spaceId, month: month, budgetId: budgetId),
  );

  /// Sets the amount to put aside every month.
  Future<bool> setMonthlySavingsGoal(Money target) => _run(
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
  }) => _run(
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
  Future<bool> deleteSavingsGoal(String goalId) => _run(
    (spaceId, month) => ref
        .read(budgetChangesProvider)
        .deleteSavingsGoal(spaceId: spaceId, month: month, goalId: goalId),
  );

  /// Starts the budget months on [day].
  Future<bool> setMonthStartDay(int day) => _run(
    (spaceId, _) =>
        ref.read(budgetChangesProvider).setMonthStartDay(spaceId, day),
  );
}
