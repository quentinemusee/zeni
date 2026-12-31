import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';

/// Shared expenses, the balances they create and their settlements.
abstract interface class SharedExpensesRepository {
  /// Every shared expense the user can see, from the cache.
  Stream<List<SharedExpense>> watchExpenses();

  /// The settlements of [spaceId], newest first, from the cache.
  Stream<List<Settlement>> watchSettlements(String spaceId);

  /// The balance of each member of [spaceId], from the cache.
  Stream<List<MemberBalance>> watchBalances(String spaceId);

  /// The payments that settle [spaceId], from the cache.
  Stream<List<SettleTransfer>> watchPlan(String spaceId);

  /// The transfers of the user that may have paid a debt of [spaceId], from
  /// the cache.
  Stream<List<DebtPayment>> watchPayments(String spaceId);

  /// Fetches every shared expense and settlement, and the balances and
  /// plan of [spaceId].
  Future<Result<void, Failure>> refresh(String spaceId);

  /// Shares [transactionId] with [spaceId]: [amount] of it (all of it when
  /// null), divided by [shares] (the space's default split when null).
  Future<Result<void, Failure>> share({
    required String transactionId,
    required String spaceId,
    Money? amount,
    List<ExpenseShare>? shares,
  });

  /// Divides a shared expense by [shares], or by the space's default split
  /// when null.
  Future<Result<void, Failure>> setShares(
    String transactionId,
    List<ExpenseShare>? shares,
  );

  /// Puts the shared part of [transactionId] in [categoryId].
  Future<Result<void, Failure>> setCategory(
    String transactionId,
    String categoryId,
  );

  /// Takes a shared expense back.
  Future<Result<void, Failure>> unshare(String transactionId);

  /// Records that [transfer] was paid.
  Future<Result<void, Failure>> recordSettlement(SettleTransfer transfer);

  /// Deletes a settlement.
  Future<Result<void, Failure>> deleteSettlement(String settlementId);
}
