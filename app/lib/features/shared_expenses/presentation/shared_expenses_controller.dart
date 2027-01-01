import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';

part 'shared_expenses_controller.g.dart';

/// Shares expenses and settles debts; the error of the state is a
/// [Failure].
@riverpod
class SharedExpensesController extends _$SharedExpensesController {
  @override
  FutureOr<void> build() {}

  /// Shares [transaction] with [space]: [amount] of it, divided by [shares]
  /// (the space's split when null). Tells whether the server has it or the
  /// phone keeps it for later, `null` when it failed.
  Future<Made?> share(
    AccountTransaction transaction, {
    required Space space,
    required Money amount,
    List<ExpenseShare>? shares,
  }) => _share(
    transaction,
    space: space,
    wanted: Sharing(
      spaceId: space.id,
      cents: amount.cents,
      shares: _parts(shares),
    ),
    balanced: space.sharedExpenseMode == SharedExpenseMode.commonBalanced,
    online: (repository) => repository.share(
      transactionId: transaction.id,
      spaceId: space.id,
      amount: amount == transaction.amount ? null : amount,
      shares: shares,
    ),
  );

  /// Divides [expense], that is [transaction], by [shares], or by the split
  /// of [space]. Ends as [share] does.
  Future<Made?> setShares(
    AccountTransaction transaction,
    SharedExpense expense,
    List<ExpenseShare>? shares, {
    required Space? space,
  }) => _share(
    transaction,
    space: space,
    wanted: Sharing(
      spaceId: expense.spaceId,
      cents: expense.amount.cents,
      shares: _parts(shares),
    ),
    balanced: expense.balanced,
    online: (repository) => repository.setShares(transaction.id, shares),
  );

  /// Puts the shared part of [transactionId] in [categoryId].
  Future<bool> setCategory(String transactionId, String categoryId) =>
      _run((repository) => repository.setCategory(transactionId, categoryId));

  /// Takes [transaction] back from [space]. Ends as [share] does.
  Future<Made?> unshare(
    AccountTransaction transaction, {
    required Space? space,
  }) => _share(
    transaction,
    space: space,
    wanted: const Sharing.none(),
    balanced: false,
    online: (repository) => repository.unshare(transaction.id),
  );

  /// Records that [transfer] was paid, between members called [fromName] and
  /// [toName]. Ends as [share] does.
  Future<Made?> settle(
    SettleTransfer transfer, {
    required String fromName,
    required String toName,
  }) async {
    final l10n = ref.read(translationsProvider);
    final spaces = await ref.read(spacesRepositoryProvider).watchSpaces().first;
    final space = spaces.where((s) => s.id == transfer.spaceId).firstOrNull;
    if (!ref.mounted) return null;
    final seen = await ref
        .read(lateChangesProvider.notifier)
        .seenSettlements(
          transfer.spaceId,
          from: transfer.fromUser,
          to: transfer.toUser,
        );
    if (!ref.mounted) return null;
    return await _make(
      SettleChange(
        spaceId: transfer.spaceId,
        fromUser: transfer.fromUser,
        toUser: transfer.toUser,
        amount: transfer.amount,
        seen: seen,
        spaceName: space == null ? '' : spaceLabel(l10n, space),
        fromName: fromName,
        toName: toName,
      ),
      (repository) => repository.recordSettlement(transfer),
    );
  }

  /// Deletes a settlement.
  Future<bool> deleteSettlement(String settlementId) =>
      _run((repository) => repository.deleteSettlement(settlementId));

  static List<({String userId, int cents})>? _parts(
    List<ExpenseShare>? shares,
  ) => shares == null
      ? null
      : [
          for (final share in shares)
            (userId: share.userId, cents: share.amount.cents),
        ];

  /// Makes [transaction] shared as [wanted], from what the screen shows now.
  Future<Made?> _share(
    AccountTransaction transaction, {
    required Space? space,
    required Sharing wanted,
    required bool balanced,
    required Future<Result<void, Failure>> Function(SharedExpensesRepository)
    online,
  }) async {
    final me = ref.read(authUserIdProvider);
    if (me == null) return await _run(online) ? const Made.saved() : null;
    final l10n = ref.read(translationsProvider);
    final shown =
        (await ref.read(sharedExpensesRepositoryProvider).watchExpenses().first)
            .where((expense) => expense.transactionId == transaction.id)
            .firstOrNull;
    if (!ref.mounted) return null;
    return await _make(
      ShareChange(
        transactionId: transaction.id,
        wanted: wanted,
        seen: shown == null
            ? const Sharing.none()
            : Sharing(
                spaceId: shown.spaceId,
                cents: shown.amount.cents,
                // None: shared on this phone with a split it does not know.
                shares: shown.shares.isEmpty ? null : _parts(shown.shares),
              ),
        spaceId: transaction.spaceId,
        label: transaction.title,
        currency: transaction.amount.currency,
        payerId: me,
        balanced: balanced,
        spaceName: space == null ? '' : spaceLabel(l10n, space),
      ),
      online,
    );
  }

  /// Makes [change]: [online] when the server answers, kept on the phone
  /// when it cannot be reached and takes such changes late.
  Future<Made?> _make(
    Change change,
    Future<Result<void, Failure>> Function(SharedExpensesRepository) online,
  ) async {
    final late = ref.read(lateChangesProvider.notifier);
    Made? made;
    await _run((repository) async {
      final result = await late.make(change, attempt: () => online(repository));
      made = result.valueOrNull;
      return result;
    }, isSaved: () => !(made?.isKept ?? false));
    return made;
  }

  Future<bool> _run(
    Future<Result<void, Failure>> Function(SharedExpensesRepository) action, {
    bool Function()? isSaved,
  }) async {
    final sync = ref.read(appSyncProvider.notifier);
    final repository = ref.read(sharedExpensesRepositoryProvider);
    final spaceId = ref.read(currentSpaceProvider).value?.id;
    state = const AsyncLoading();
    final result = await action(repository);
    if (result.isOk && (isSaved?.call() ?? true)) {
      // What the page shows, in one round: the user is not kept waiting for
      // the transactions, budgets and balances it also changes, which follow.
      if (spaceId != null) await repository.refresh(spaceId);
      unawaited(sync.refresh());
    }
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
