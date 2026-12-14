import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_day.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/usecases/split_transaction.dart';

part 'transactions_providers.g.dart';

/// The transactions the current space shows, from the cache: those of its
/// accounts, of the personal accounts its members show in full there, and
/// its shared expenses.
@riverpod
Stream<List<AccountTransaction>> transactions(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final visibilities =
      ref.watch(accountVisibilitiesProvider).value ??
      const <AccountVisibilityKey, AccountVisibility>{};
  return ref
      .watch(transactionsRepositoryProvider)
      .watchTransactions()
      .map(
        (transactions) => [
          if (space != null)
            for (final transaction in transactions)
              if (transaction.sharedSpaceId == space.id ||
                  accountShownIn(
                    accountId: transaction.accountId,
                    accountSpaceId: transaction.spaceId,
                    spaceId: space.id,
                    visibilities: visibilities,
                    details: true,
                  ))
                transaction,
        ],
      );
}

/// The categories of the user's spaces, from the cache.
@riverpod
Stream<List<Category>> categories(Ref ref) =>
    ref.watch(transactionsRepositoryProvider).watchCategories();

/// The categorization rules, from the cache.
@riverpod
Stream<List<CategorizationRule>> categorizationRules(Ref ref) =>
    ref.watch(transactionsRepositoryProvider).watchRules();

/// The parts of a transaction, from the cache.
@riverpod
Stream<List<TransactionSplit>> transactionSplits(
  Ref ref,
  String transactionId,
) => ref.watch(transactionsRepositoryProvider).watchSplits(transactionId);

/// The categories by id.
@riverpod
Map<String, Category> categoriesById(Ref ref) => {
  for (final category in ref.watch(categoriesProvider).value ?? <Category>[])
    category.id: category,
};

/// The "uncategorized" category id of each space.
@riverpod
Map<String, String> uncategorizedIds(Ref ref) => {
  for (final category in ref.watch(categoriesProvider).value ?? <Category>[])
    if (category.systemKind == CategorySystemKind.uncategorized)
      category.spaceId: category.id,
};

/// The transactions still to sort in the period shown (whatever the accounts
/// or the search chosen); none until that period is known.
@riverpod
int uncategorizedCount(Ref ref) {
  final period = ref.watch(shownTransactionPeriodProvider);
  if (period == null && ref.watch(transactionPeriodSpanProvider) != null) {
    return 0;
  }
  final ids = ref.watch(uncategorizedIdsProvider);
  final transactions = ref.watch(transactionsProvider).value ?? [];
  return transactions
      .where(
        (t) =>
            t.categoryId != null &&
            t.categoryId == ids[t.spaceId] &&
            (period == null || period.containsDay(t.bookedAt)),
      )
      .length;
}

/// What the transaction list shows.
@riverpod
class TransactionFilterState extends _$TransactionFilterState {
  @override
  TransactionFilter build() => const TransactionFilter();

  /// Replaces the filter.
  // Riverpod notifiers expose their state through methods, not setters.
  // ignore: use_setters_to_change_properties
  void set(TransactionFilter filter) => state = filter;
}

/// Whether the list only shows the transactions to sort.
@riverpod
class ToSortOnly extends _$ToSortOnly {
  @override
  bool build() => false;

  /// Shows only the transactions to sort, or all of them.
  void toggle() => state = !state;
}

/// The span of the period shown; `null` shows every date.
@riverpod
class TransactionPeriodSpan extends _$TransactionPeriodSpan {
  @override
  PeriodSpan? build() => PeriodSpan.month;

  /// Shows periods of [span] (every date when `null`), from the current one.
  void set(PeriodSpan? span) {
    state = span;
    ref.read(transactionPeriodOffsetProvider.notifier).reset();
  }
}

/// How many periods before (negative) the current one the list shows.
@riverpod
class TransactionPeriodOffset extends _$TransactionPeriodOffset {
  @override
  int build() => 0;

  /// Moves [count] periods later (earlier when negative).
  void move(int count) => state += count;

  /// Back to the current period.
  void reset() => state = 0;
}

/// The period shown; `null` for every date, or until the space is synced.
@riverpod
TransactionPeriod? shownTransactionPeriod(Ref ref) {
  final span = ref.watch(transactionPeriodSpanProvider);
  final current = ref.watch(currentBudgetMonthProvider);
  final space = ref.watch(currentSpaceProvider).value;
  if (span == null || current == null || space == null) return null;
  return TransactionPeriod.containing(
    current,
    span,
    startDay: space.budgetMonthStartDay,
  ).shifted(ref.watch(transactionPeriodOffsetProvider));
}

/// The transactions passing the filter and the period, newest first.
@riverpod
List<AccountTransaction> transactionsInView(Ref ref) {
  final filter = ref
      .watch(transactionFilterStateProvider)
      .copyWith(period: ref.watch(shownTransactionPeriodProvider));
  final transactions = ref.watch(transactionsProvider).value ?? [];
  return transactions.where(filter.matches).toList();
}

/// The transactions still to sort among the ones in view.
@riverpod
int toSortInViewCount(Ref ref) {
  final ids = ref.watch(uncategorizedIdsProvider);
  return ref
      .watch(transactionsInViewProvider)
      .where((t) => t.categoryId != null && t.categoryId == ids[t.spaceId])
      .length;
}

/// The transactions in view, by day.
@riverpod
List<TransactionDay> transactionDays(Ref ref) {
  final toSortOnly = ref.watch(toSortOnlyProvider);
  final ids = ref.watch(uncategorizedIdsProvider);
  return TransactionDay.group(
    ref
        .watch(transactionsInViewProvider)
        .where(
          (t) =>
              !toSortOnly ||
              (t.categoryId != null && t.categoryId == ids[t.spaceId]),
        ),
  );
}

/// How many other transactions of the space share the label of
/// [transactionId] and are still sorted automatically.
@riverpod
int identicalAutoCount(Ref ref, String transactionId) {
  final transactions = ref.watch(transactionsProvider).value ?? [];
  final source = transactions.where((t) => t.id == transactionId).firstOrNull;
  if (source == null || source.normalizedLabel.isEmpty) return 0;
  return transactions
      .where(
        (t) =>
            t.id != source.id &&
            t.spaceId == source.spaceId &&
            t.normalizedLabel == source.normalizedLabel &&
            !t.manuallyCategorized &&
            !t.isTransfer &&
            !t.isSplit,
      )
      .length;
}

@riverpod
SplitTransaction splitTransaction(Ref ref) =>
    SplitTransaction(ref.watch(transactionsRepositoryProvider));
