import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';

part 'shared_expenses_providers.g.dart';

/// Every shared expense the user can see, from the cache.
@riverpod
Stream<List<SharedExpense>> sharedExpenses(Ref ref) =>
    ref.watch(sharedExpensesRepositoryProvider).watchExpenses();

/// The shared expenses by transaction id.
@riverpod
Map<String, SharedExpense> sharedExpensesById(Ref ref) => {
  for (final expense
      in ref.watch(sharedExpensesProvider).value ?? const <SharedExpense>[])
    expense.transactionId: expense,
};

/// The settlements of [spaceId], newest first, from the cache.
@riverpod
Stream<List<Settlement>> settlements(Ref ref, String spaceId) =>
    ref.watch(sharedExpensesRepositoryProvider).watchSettlements(spaceId);

/// The balance of each member of [spaceId], from the cache.
@riverpod
Stream<List<MemberBalance>> memberBalances(Ref ref, String spaceId) =>
    ref.watch(sharedExpensesRepositoryProvider).watchBalances(spaceId);

/// The payments that settle [spaceId], from the cache.
@riverpod
Stream<List<SettleTransfer>> settlePlan(Ref ref, String spaceId) =>
    ref.watch(sharedExpensesRepositoryProvider).watchPlan(spaceId);

/// The transfers of the user that may have paid a debt of [spaceId], from the
/// cache.
@riverpod
Stream<List<DebtPayment>> debtPayments(Ref ref, String spaceId) =>
    ref.watch(sharedExpensesRepositoryProvider).watchPayments(spaceId);
