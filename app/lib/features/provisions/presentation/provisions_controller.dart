import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'provisions_controller.g.dart';

/// Runs the provision actions on the personal space in the current budget
/// month; errors carry a `Failure`.
@riverpod
class ProvisionsController extends _$ProvisionsController {
  @override
  FutureOr<void> build() {}

  Future<bool> _run(
    Future<Result<void, Failure>> Function(String spaceId, BudgetMonth month)
    action,
  ) async {
    final space = ref.read(personalSpaceProvider).value;
    final month = ref.read(currentBudgetMonthProvider);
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

  /// Fetches the provisions, recurring series and balance header.
  Future<bool> refresh() => _run(
    (spaceId, month) =>
        ref.read(provisionsRepositoryProvider).refresh(spaceId, month),
  );

  /// Creates or updates a provision.
  Future<bool> save({
    required String name,
    required Money amount,
    required String? categoryId,
    required List<DueDate> dueDates,
    required String? matchPattern,
    required int tolerancePercent,
    String? provisionId,
  }) => _run(
    (spaceId, month) => ref
        .read(provisionChangesProvider)
        .save(
          spaceId: spaceId,
          month: month,
          name: name,
          amount: amount,
          categoryId: categoryId,
          dueDates: dueDates,
          matchPattern: matchPattern,
          tolerancePercent: tolerancePercent,
          provisionId: provisionId,
        ),
  );

  /// Deletes a provision.
  Future<bool> delete(String provisionId) => _run(
    (spaceId, month) => ref
        .read(provisionChangesProvider)
        .delete(spaceId: spaceId, month: month, provisionId: provisionId),
  );

  /// Links [transactionId] to [provisionId], or unlinks it when null.
  Future<bool> link(String transactionId, String? provisionId) => _run(
    (spaceId, month) => ref
        .read(provisionChangesProvider)
        .link(
          spaceId: spaceId,
          month: month,
          transactionId: transactionId,
          provisionId: provisionId,
        ),
  );
}
