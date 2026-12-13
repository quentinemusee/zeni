import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';

/// The longest provision name the server accepts.
const provisionNameMaxLength = 50;

/// Changes provisions and their links, then refreshes them and the budget
/// month (provision shares count in the budgets).
final class ProvisionChanges {
  /// Creates the use case.
  const new(this._provisions, this._budgets);

  final ProvisionsRepository _provisions;
  final BudgetsRepository _budgets;

  Future<Result<void, Failure>> _thenRefresh(
    Future<Result<void, Failure>> change,
    String spaceId,
    BudgetMonth month,
  ) async {
    final changed = await change;
    if (changed case Err(:final failure)) return Err(failure);
    final refreshed = await _provisions.refresh(spaceId, month);
    if (refreshed case Err(:final failure)) return Err(failure);
    return await _budgets.refresh(spaceId, month);
  }

  /// Creates or updates a provision; the name, a positive amount and due
  /// dates in different months are required.
  Future<Result<void, Failure>> save({
    required String spaceId,
    required BudgetMonth month,
    required String name,
    required Money amount,
    required String? categoryId,
    required List<DueDate> dueDates,
    required String? matchPattern,
    required int tolerancePercent,
    String? provisionId,
  }) async {
    final trimmed = name.trim();
    final months = {for (final date in dueDates) date.month};
    if (trimmed.isEmpty ||
        trimmed.length > provisionNameMaxLength ||
        amount.cents <= 0 ||
        dueDates.isEmpty ||
        months.length != dueDates.length ||
        tolerancePercent < 0 ||
        tolerancePercent > 100) {
      return const Err(InvalidInputFailure());
    }
    final pattern = matchPattern?.trim();
    return await _thenRefresh(
      _provisions.saveProvision(
        spaceId: spaceId,
        name: trimmed,
        amount: amount,
        categoryId: categoryId,
        dueDates: [...dueDates]..sort(),
        matchPattern: pattern == null || pattern.isEmpty ? null : pattern,
        tolerancePercent: tolerancePercent,
        provisionId: provisionId,
      ),
      spaceId,
      month,
    );
  }

  /// Deletes a provision.
  Future<Result<void, Failure>> delete({
    required String spaceId,
    required BudgetMonth month,
    required String provisionId,
  }) => _thenRefresh(_provisions.deleteProvision(provisionId), spaceId, month);

  /// Links [transactionId] to [provisionId], or unlinks it when
  /// [provisionId] is null.
  Future<Result<void, Failure>> link({
    required String spaceId,
    required BudgetMonth month,
    required String transactionId,
    required String? provisionId,
  }) => _thenRefresh(
    provisionId == null
        ? _provisions.unlink(transactionId)
        : _provisions.link(transactionId, provisionId),
    spaceId,
    month,
  );
}
