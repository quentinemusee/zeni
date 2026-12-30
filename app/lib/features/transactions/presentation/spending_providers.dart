import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/spending_rules.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'spending_providers.g.dart';

/// The parts of the split and shared transactions, by transaction id.
@riverpod
Stream<Map<String, List<TransactionSplit>>> transactionParts(Ref ref) =>
    ref.watch(transactionsRepositoryProvider).watchParts();

/// The same as the server has them, for the figures: a transaction split
/// without a connection counts as before until the server takes it.
@riverpod
Stream<Map<String, List<TransactionSplit>>> savedTransactionParts(Ref ref) =>
    ref.watch(savedTransactionsRepositoryProvider).watchParts();

/// What a transaction adds to the spending of the space, in cents; with
/// `categoryId`, to this category only.
typedef SpentCents = int Function(
  AccountTransaction transaction, {
  String? categoryId,
});

/// What a transaction adds to the spending of each category of the space, in
/// cents.
typedef SpentByCategory = Map<String, int> Function(
  AccountTransaction transaction,
);

/// How each transaction counts as spending in the current space (see
/// [SpendingRules]), in [currency]: an expense in another one counts for
/// nothing, as for the budgets of the server.
@riverpod
SpentCents spentCents(Ref ref, Currency currency) {
  final (:counts, :rules) = ref.watch(_spendingProvider);
  return (transaction, {categoryId}) =>
      transaction.amount.currency == currency && counts(transaction)
      ? rules.spentCents(transaction, categoryId: categoryId)
      : 0;
}

/// The same, one category at a time and in the currency of the transaction:
/// who adds them up keeps to one currency.
@riverpod
SpentByCategory spentByCategory(Ref ref) {
  final (:counts, :rules) = ref.watch(_spendingProvider);
  return (transaction) =>
      counts(transaction) ? rules.spentByCategory(transaction) : const {};
}

/// The rules of the current space, and which transactions they are about:
/// those of current accounts, and the expenses shared with it.
@riverpod
({bool Function(AccountTransaction transaction) counts, SpendingRules rules})
_spending(Ref ref) {
  final spaceId = ref.watch(
    currentSpaceProvider.select((space) => space.value?.id),
  );
  final accounts = ref.watch(accountsByIdProvider);
  return (
    counts: (transaction) =>
        accounts[transaction.accountId]?.kind == AccountKind.checking ||
        transaction.sharedSpaceId == spaceId,
    rules: SpendingRules(
      spaceId: spaceId ?? '',
      categories: ref.watch(categoriesByIdProvider),
      splits: ref.watch(savedTransactionPartsProvider).value ?? const {},
      provisioned: {...?ref.watch(provisionLinksProvider).value?.keys},
    ),
  );
}
