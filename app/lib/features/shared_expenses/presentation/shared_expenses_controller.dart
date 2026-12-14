import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';

part 'shared_expenses_controller.g.dart';

/// Shares expenses and settles debts; the error of the state is a
/// [Failure].
@riverpod
class SharedExpensesController extends _$SharedExpensesController {
  @override
  FutureOr<void> build() {}

  /// Shares [transactionId] with [spaceId]: [amount] of it (all of it when
  /// null), divided by [shares] (the space's split when null).
  Future<bool> share({
    required String transactionId,
    required String spaceId,
    Money? amount,
    List<ExpenseShare>? shares,
  }) => _run(
    (repository) => repository.share(
      transactionId: transactionId,
      spaceId: spaceId,
      amount: amount,
      shares: shares,
    ),
  );

  /// Divides a shared expense by [shares], or by the space's split.
  Future<bool> setShares(String transactionId, List<ExpenseShare>? shares) =>
      _run((repository) => repository.setShares(transactionId, shares));

  /// Puts the shared part of [transactionId] in [categoryId].
  Future<bool> setCategory(String transactionId, String categoryId) =>
      _run((repository) => repository.setCategory(transactionId, categoryId));

  /// Takes a shared expense back.
  Future<bool> unshare(String transactionId) =>
      _run((repository) => repository.unshare(transactionId));

  /// Records that [transfer] was paid.
  Future<bool> settle(SettleTransfer transfer) =>
      _run((repository) => repository.recordSettlement(transfer));

  /// Deletes a settlement.
  Future<bool> deleteSettlement(String settlementId) =>
      _run((repository) => repository.deleteSettlement(settlementId));

  Future<bool> _run(
    Future<Result<void, Failure>> Function(SharedExpensesRepository) action,
  ) async {
    state = const AsyncLoading();
    final result = await action(ref.read(sharedExpensesRepositoryProvider));
    if (result.isOk && ref.mounted) {
      // The transactions, budgets and balances it changes; the listener
      // keeps the sharing controller alive meanwhile.
      final sharing = ref.listen(sharingControllerProvider, (_, _) {});
      try {
        await ref.read(sharingControllerProvider.notifier).refreshAll();
      } finally {
        sharing.close();
      }
    }
    if (!ref.mounted) return false;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
