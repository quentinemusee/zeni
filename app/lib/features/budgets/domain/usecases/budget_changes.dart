import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// The longest project name the server accepts.
const projectNameMaxLength = 50;

/// Changes budgets and savings goals, then refreshes the month shown (the
/// server recomputes the progress).
final class BudgetChanges {
  /// Creates the use case.
  const new(this._budgets, this._spaces);

  final BudgetsRepository _budgets;
  final SpacesRepository _spaces;

  Future<Result<void, Failure>> _thenRefresh(
    Future<Result<void, Failure>> change,
    String spaceId,
    BudgetMonth month,
  ) async {
    final changed = await change;
    if (changed case Err(:final failure)) return Err(failure);
    return await _budgets.refresh(spaceId, month);
  }

  /// Sets the budget of [categoryId] (`null`: the month's total).
  Future<Result<void, Failure>> setBudget({
    required String spaceId,
    required BudgetMonth month,
    required String? categoryId,
    required Money amount,
    required bool rollover,
  }) async {
    if (amount.cents <= 0) return const Err(InvalidInputFailure());
    return await _thenRefresh(
      _budgets.setBudget(
        spaceId: spaceId,
        categoryId: categoryId,
        amount: amount,
        rollover: rollover,
      ),
      spaceId,
      month,
    );
  }

  /// Ends a budget.
  Future<Result<void, Failure>> deleteBudget({
    required String spaceId,
    required BudgetMonth month,
    required String budgetId,
  }) => _thenRefresh(_budgets.deleteBudget(budgetId), spaceId, month);

  /// Sets the amount to put aside every month.
  Future<Result<void, Failure>> setMonthlySavingsGoal({
    required String spaceId,
    required BudgetMonth month,
    required Money target,
  }) async {
    if (target.cents <= 0) return const Err(InvalidInputFailure());
    return await _thenRefresh(
      _budgets.setMonthlySavingsGoal(spaceId, target),
      spaceId,
      month,
    );
  }

  /// Creates a project when [projectId] is null, else updates it. [saved]
  /// is ignored by the progress while an account is followed.
  Future<Result<void, Failure>> saveProject({
    required String spaceId,
    required BudgetMonth month,
    required String name,
    required Money target,
    required DateTime dueOn,
    required String? accountId,
    required Money saved,
    String? projectId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.length > projectNameMaxLength ||
        target.cents <= 0 ||
        saved.cents < 0) {
      return const Err(InvalidInputFailure());
    }
    return await _thenRefresh(
      _budgets.saveProject(
        spaceId: spaceId,
        name: trimmed,
        target: target,
        dueOn: DateTime(dueOn.year, dueOn.month, dueOn.day),
        accountId: accountId,
        saved: saved,
        projectId: projectId,
      ),
      spaceId,
      month,
    );
  }

  /// Deletes the monthly goal or a project.
  Future<Result<void, Failure>> deleteSavingsGoal({
    required String spaceId,
    required BudgetMonth month,
    required String goalId,
  }) => _thenRefresh(_budgets.deleteSavingsGoal(goalId), spaceId, month);

  /// Starts the budget months of [spaceId] on [day], then refreshes the
  /// spaces (the month shown follows the new start day).
  Future<Result<void, Failure>> setMonthStartDay(
    String spaceId,
    int day,
  ) async {
    if (day < 1 || day > 31) return const Err(InvalidInputFailure());
    final changed = await _budgets.setMonthStartDay(spaceId, day);
    if (changed case Err(:final failure)) return Err(failure);
    return await _spaces.refresh();
  }
}
