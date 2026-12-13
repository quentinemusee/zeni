import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';

part 'budgets_dtos.freezed.dart';
part 'budgets_dtos.g.dart';

/// A `public.budget_month_bounds` row.
@freezed
abstract class BudgetMonthBoundsDto with _$BudgetMonthBoundsDto {
  const factory({required DateTime startsOn, required DateTime endsOn}) =
      _BudgetMonthBoundsDto;

  factory fromJson(Map<String, Object?> json) =>
      _$BudgetMonthBoundsDtoFromJson(json);
}

/// A `public.month_summary` row.
@freezed
abstract class MonthSummaryDto with _$MonthSummaryDto {
  const factory({
    required String currency,
    required int incomeCents,
    required int spentCents,
    required int savedCents,
  }) = _MonthSummaryDto;

  factory fromJson(Map<String, Object?> json) =>
      _$MonthSummaryDtoFromJson(json);
}

/// A `public.budget_progress` row.
@freezed
abstract class BudgetProgressDto with _$BudgetProgressDto {
  const factory({
    required String budgetId,
    required String currency,
    required int amountCents,
    required bool rollover,
    required int carriedCents,
    required int availableCents,
    required int spentCents,
    String? categoryId,
  }) = _BudgetProgressDto;

  factory fromJson(Map<String, Object?> json) =>
      _$BudgetProgressDtoFromJson(json);
}

/// A `public.savings_goal_progress` row.
@freezed
abstract class SavingsGoalProgressDto with _$SavingsGoalProgressDto {
  const factory({
    required String goalId,
    required SavingsGoalKind kind,
    required String currency,
    required int targetCents,
    required int savedCents,
    String? name,
    DateTime? dueOn,
    String? accountId,
    int? monthsLeft,
    int? monthlyEffortCents,
  }) = _SavingsGoalProgressDto;

  factory fromJson(Map<String, Object?> json) =>
      _$SavingsGoalProgressDtoFromJson(json);
}
