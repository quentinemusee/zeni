import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';

/// Budgets, savings goals and their progress, computed by the server.
abstract interface class BudgetsRepository {
  /// The cached overview of [month] in [spaceId], `null` until fetched.
  Stream<BudgetOverview?> watchOverview(String spaceId, BudgetMonth month);

  /// Fetches the overview of [month] in [spaceId] into the cache.
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month);

  /// The cached figures of the [months] budget months of [spaceId] that end
  /// with [until], by month and in the order of their currencies; a month
  /// without any is left out.
  Stream<Map<BudgetMonth, List<MonthSummary>>> watchSummaries(
    String spaceId, {
    required BudgetMonth until,
    required int months,
  });

  /// Fetches those figures into the cache.
  Future<Result<void, Failure>> refreshSummaries(
    String spaceId, {
    required BudgetMonth until,
    required int months,
  });

  /// Sets the budget of [categoryId] (`null`: the month's total) from the
  /// current budget month on.
  Future<Result<void, Failure>> setBudget({
    required String spaceId,
    required String? categoryId,
    required Money amount,
    required bool rollover,
  });

  /// Ends a budget from the current budget month on.
  Future<Result<void, Failure>> deleteBudget(String budgetId);

  /// Sets the amount to put aside every month.
  Future<Result<void, Failure>> setMonthlySavingsGoal(
    String spaceId,
    Money target,
  );

  /// Creates a project when [projectId] is null, else updates it.
  Future<Result<void, Failure>> saveProject({
    required String spaceId,
    required String name,
    required Money target,
    required DateTime dueOn,
    required String? accountId,
    required Money saved,
    String? projectId,
  });

  /// Deletes the monthly goal or a project.
  Future<Result<void, Failure>> deleteSavingsGoal(String goalId);

  /// Starts the budget months of [spaceId] on [day] (1 to 31).
  Future<Result<void, Failure>> setMonthStartDay(String spaceId, int day);
}
