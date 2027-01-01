import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/ignored_series.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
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
    final space = ref.read(currentSpaceProvider).value;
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

  /// Runs a change, which the use cases show in the current month; the
  /// budget screen may show another one.
  Future<bool> _change(
    Future<Result<void, Failure>> Function(String spaceId, BudgetMonth month)
    action,
  ) async {
    final totals = ref.read(totalsRefresherProvider.notifier);
    final elsewhere = ref.read(budgetMonthOffsetProvider) != 0;
    final done = await _run(action);
    if (done && elsewhere) totals.soon();
    if (done && ref.mounted) refreshRequests(ref);
    return done;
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
    String? sourceTransactionId,
    String? provisionId,
  }) => _change(
    (spaceId, month) => ref
        .read(provisionChangesProvider)
        .save(
          spaceId: spaceId,
          month: month,
          name: name,
          amount: amount,
          categoryId: categoryId,
          dueDates: dueDates,
          sourceTransactionId: sourceTransactionId,
          provisionId: provisionId,
        ),
  );

  /// Deletes a provision.
  Future<bool> delete(String provisionId) => _change(
    (spaceId, month) => ref
        .read(provisionChangesProvider)
        .delete(spaceId: spaceId, month: month, provisionId: provisionId),
  );

  /// Stops expecting [series]. It leaves the screen at once; what is
  /// available follows.
  Future<bool> ignoreSeries(RecurringSeries series) async {
    final totals = ref.read(totalsRefresherProvider.notifier);
    final repository = ref.read(provisionsRepositoryProvider);
    final done = await _run(
      (spaceId, _) => repository.ignoreSeries(spaceId, series),
    );
    if (done) totals.soon();
    return done;
  }

  /// Expects [series] again.
  Future<bool> restoreSeries(IgnoredSeries series) async {
    final totals = ref.read(totalsRefresherProvider.notifier);
    final repository = ref.read(provisionsRepositoryProvider);
    final done = await _run((spaceId, month) async {
      final restored = await repository.restoreSeries(spaceId, series);
      if (restored case Err()) return restored;
      return await repository.refresh(spaceId, month);
    });
    if (done) totals.soon();
    return done;
  }

  /// Links [transactionId] to [provisionId], or unlinks it when null.
  Future<bool> link(String transactionId, String? provisionId) => _change(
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
