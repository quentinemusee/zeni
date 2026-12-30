import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/domain/entities/money_flow.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_query.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/domain/usecases/copy_category.dart';
import 'package:zeni/features/transactions/domain/usecases/identical_transactions.dart';
import 'package:zeni/features/transactions/domain/usecases/split_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';

part 'transactions_providers.g.dart';

/// The transactions the current space shows, from the cache: those of its
/// accounts, of the personal accounts its members show in full there, and
/// its shared expenses.
@riverpod
Stream<List<AccountTransaction>> transactions(Ref ref) =>
    _shownIn(ref, ref.watch(transactionsRepositoryProvider));

/// The same as the server has them, without the changes the phone keeps:
/// what the figures the server works out are made of. A series drawn from
/// these stays in step with those figures.
@riverpod
Stream<List<AccountTransaction>> savedTransactions(Ref ref) =>
    _shownIn(ref, ref.watch(savedTransactionsRepositoryProvider));

Stream<List<AccountTransaction>> _shownIn(
  Ref ref,
  TransactionsRepository repository,
) {
  final space = ref.watch(currentSpaceProvider).value;
  final visibilities =
      ref.watch(accountVisibilitiesProvider).value ??
      const <AccountVisibilityKey, AccountVisibility>{};
  return repository.watchTransactions().map(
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

/// The accounts and cards whose operations show in the current space: the
/// bank fills them, or a file did, and their owner shows more than their
/// balance.
@riverpod
List<Account> accountsWithOperations(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final visibilities =
      ref.watch(accountVisibilitiesProvider).value ??
      const <AccountVisibilityKey, AccountVisibility>{};
  final filled = {
    for (final transaction
        in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
      transaction.accountId,
  };
  return [
    if (space != null)
      for (final account in ref.watch(accountsProvider).value ?? <Account>[])
        if ((!account.isManual || filled.contains(account.id)) &&
            accountShownIn(
              accountId: account.id,
              accountSpaceId: account.spaceId,
              spaceId: space.id,
              visibilities: visibilities,
              details: true,
            ))
          account,
    ...?ref.watch(cardsProvider).value,
  ];
}

/// The transactions of [accountId] passing [choice], newest first.
@riverpod
List<AccountTransaction> accountTransactions(
  Ref ref,
  String accountId, {
  TransactionChoice choice = TransactionChoice.all,
}) => [
  for (final transaction
      in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
    if (transaction.accountId == accountId &&
        switch (choice) {
          TransactionChoice.all => true,
          TransactionChoice.toSort => ref.watch(isToSortProvider)(transaction),
          // For one account, a transfer to another one is money going out.
          TransactionChoice.spending => transaction.amount.isNegative,
          TransactionChoice.income => !transaction.amount.isNegative,
        })
      transaction,
];

/// What went out of [accountId] this budget month.
@riverpod
Money accountSpentThisMonth(Ref ref, String accountId) {
  final month = ref.watch(currentBudgetMonthProvider);
  final space = ref.watch(currentSpaceProvider).value;
  final startDay = space?.budgetMonthStartDay;
  if (month == null || space == null || startDay == null) {
    return const Money.eur(0);
  }
  return MoneyFlow.of(
    ref
        .watch(accountTransactionsProvider(accountId))
        .where(
          (transaction) =>
              BudgetMonth.containing(
                transaction.bookedAt,
                startDay: startDay,
              ) ==
              month,
        ),
    transfers: true,
    // A card or an account is in one currency, told even without operations.
    main:
        ref.watch(accountsByIdProvider)[accountId]?.balance.currency ??
        space.mainCurrency,
  ).outgoing;
}

/// Every cached account by id, cards included.
@riverpod
Map<String, Account> accountsById(Ref ref) => {
  for (final account in ref.watch(cachedAccountsProvider).value ?? <Account>[])
    account.id: account,
};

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

/// Who created the categories of [spaceId], by category id: the names of the
/// other members.
@riverpod
Map<String, String> categoryCreators(Ref ref, String spaceId) {
  final me = ref.watch(authUserIdProvider);
  final names = {
    for (final member
        in ref.watch(spaceMembersProvider(spaceId)).value ?? <SpaceMember>[])
      if (member.userId != me) member.userId: member.displayName,
  };
  return {
    for (final category in ref.watch(categoriesByIdProvider).values)
      if (category.spaceId == spaceId) category.id: ?names[category.createdBy],
  };
}

/// What the user's own categories lack to have [categoryId]; null unless a
/// member created it in a shared space.
@riverpod
CategoryCopy? categoryCopy(Ref ref, String categoryId) {
  final categories = ref.watch(categoriesByIdProvider);
  final ownSpace = ref.watch(personalSpaceProvider).value?.id;
  final l10n = ref.watch(translationsProvider);
  final source = categories[categoryId];
  if (source == null || source.isDefault) return null;
  if (ownSpace == null || source.spaceId == ownSpace) return null;
  return CategoryCopy.of(
    source,
    categories: categories.values,
    spaceId: ownSpace,
    name: (category) => categoryName(l10n, category),
  );
}

/// The "uncategorized" category id of each space.
@riverpod
Map<String, String> uncategorizedIds(Ref ref) => {
  for (final category in ref.watch(categoriesProvider).value ?? <Category>[])
    if (category.systemKind == CategorySystemKind.uncategorized)
      category.spaceId: category.id,
};

/// Whether each transaction is still to sort: it has the "uncategorized"
/// category of its space.
@riverpod
bool Function(AccountTransaction transaction) isToSort(Ref ref) {
  final ids = ref.watch(uncategorizedIdsProvider);
  return (transaction) =>
      transaction.categoryId != null &&
      transaction.categoryId == ids[transaction.spaceId];
}

/// Every transaction still to sort in the space shown, newest first.
@riverpod
List<AccountTransaction> transactionsToSort(Ref ref) => [
  ...(ref.watch(transactionsProvider).value ?? const <AccountTransaction>[])
      .where(ref.watch(isToSortProvider)),
];

/// What the list of every transaction shows; starts afresh in each space.
@Riverpod(keepAlive: true)
class TransactionFilterState extends _$TransactionFilterState {
  /// The period to come back to after having looked everywhere.
  ({PeriodSpan? span, int offset})? _before;

  @override
  TransactionFilter build() {
    // The accounts and the months of a space mean nothing in another one.
    ref.watch(currentSpaceProvider.select((space) => space.value?.id));
    _before = null;
    return const TransactionFilter();
  }

  /// Shows every date when [next] starts looking everywhere, until a period
  /// is chosen, and comes back to the period shown before when it stops.
  void _change(TransactionFilter next) {
    final starts = !state.looksEverywhere && next.looksEverywhere;
    final ends = state.looksEverywhere && !next.looksEverywhere;
    if (starts) _before = (span: state.span, offset: state.offset);
    final before = _before;
    state = starts
        ? next.copyWith(span: null, offset: 0)
        : ends && before != null
        ? next.copyWith(span: before.span, offset: before.offset)
        : next;
  }

  /// Searches [text]; an empty one ends the search.
  void search(String text) =>
      _change(state.copyWith(text: text, span: state.span));

  /// Shows what reads like [title], in every date and account.
  void searchTitle(String title) {
    reset();
    search(TransactionQuery.exactly(title, today: ref.read(clockProvider)));
  }

  /// Shows only the accounts with these [ids], every account when empty.
  void showAccounts(Set<String> ids) =>
      state = state.copyWith(accountIds: ids, span: state.span);

  /// Shows only [choice], or everything when it is already shown.
  void choose(TransactionChoice choice) => _change(
    state.copyWith(
      choice: state.choice == choice ? TransactionChoice.all : choice,
      span: state.span,
    ),
  );

  /// Shows periods of [span] (every date when `null`), from the current one.
  void showSpan(PeriodSpan? span) =>
      state = state.copyWith(span: span, offset: 0);

  /// Moves [count] periods later (earlier when negative).
  void move(int count) =>
      state = state.copyWith(span: state.span, offset: state.offset + count);

  /// Shows [month] alone. While looking everywhere, choosing it again shows
  /// every date.
  void showMonth(BudgetMonth month) {
    final current = ref.read(currentBudgetMonthProvider);
    if (current == null) return;
    final offset = month.monthsAfter(current);
    final again = state.span == PeriodSpan.month && state.offset == offset;
    state = again && state.looksEverywhere
        ? state.copyWith(span: null, offset: 0)
        : state.copyWith(span: PeriodSpan.month, offset: offset);
  }

  /// Shows everything again, from the current month.
  void reset() {
    _before = null;
    state = const TransactionFilter();
  }
}

/// The period shown; `null` for every date, or until the space is synced.
@riverpod
TransactionPeriod? shownTransactionPeriod(Ref ref) {
  final (span, offset) = ref.watch(
    transactionFilterStateProvider.select(
      (filter) => (filter.span, filter.offset),
    ),
  );
  final current = ref.watch(currentBudgetMonthProvider);
  final space = ref.watch(currentSpaceProvider).value;
  if (span == null || current == null || space == null) return null;
  return TransactionPeriod.containing(
    current,
    span,
    startDay: space.budgetMonthStartDay,
  ).shifted(offset);
}

/// The search, read.
@riverpod
TransactionQuery transactionQuery(Ref ref) => TransactionQuery.parse(
  ref.watch(transactionFilterStateProvider.select((filter) => filter.text)),
  today: ref.watch(clockProvider),
);

/// The texts the search looks into, by transaction: what the bank wrote,
/// what the app shows, the category and the account.
@riverpod
Map<String, String> searchableTexts(Ref ref) {
  final l10n = ref.watch(translationsProvider);
  final categories = ref.watch(categoriesByIdProvider);
  final names = {
    for (final category in categories.values)
      category.id: [
        if (categories[category.parentId] case final parent?)
          categoryName(l10n, parent),
        categoryName(l10n, category),
      ].join(' '),
  };
  final accounts = ref
      .watch(accountsByIdProvider)
      .map(
        (id, account) =>
            MapEntry(id, [?account.institutionName, account.name].join(' ')),
      );
  return {
    for (final transaction
        in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
      transaction.id: foldText(
        [
          transaction.rawLabel,
          ?transaction.counterparty,
          transaction.title,
          ?names[transaction.categoryId],
          ?accounts[transaction.accountId],
        ].join(' '),
      ),
  };
}

/// The transactions passing the filter, whatever their date, newest first.
@riverpod
List<AccountTransaction> matchingTransactions(Ref ref) {
  final filter = ref.watch(transactionFilterStateProvider);
  final query = ref.watch(transactionQueryProvider);
  final isToSort = ref.watch(isToSortProvider);
  final texts = query.isEmpty
      ? const <String, String>{}
      : ref.watch(searchableTextsProvider);
  return [
    for (final transaction
        in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
      if (filter.matches(
        transaction,
        query: query,
        isToSort: isToSort,
        searchable: (transaction) => texts[transaction.id] ?? '',
      ))
        transaction,
  ];
}

/// The transactions shown: the matching ones of the period, newest first.
@riverpod
List<AccountTransaction> transactionsInView(Ref ref) {
  final matching = ref.watch(matchingTransactionsProvider);
  final period = ref.watch(shownTransactionPeriodProvider);
  if (period != null) {
    return [
      for (final transaction in matching)
        if (period.containsDay(transaction.bookedAt)) transaction,
    ];
  }
  // A month chosen but not known yet is not every date.
  final everyDate = ref.watch(
    transactionFilterStateProvider.select((filter) => filter.span == null),
  );
  return everyDate ? matching : const [];
}

/// What the matching transactions moved each budget month, oldest first.
@riverpod
List<MonthFlow> transactionMonths(Ref ref) {
  final current = ref.watch(currentBudgetMonthProvider);
  final space = ref.watch(currentSpaceProvider).value;
  if (current == null || space == null) return const [];
  return MonthFlow.series(
    ref.watch(matchingTransactionsProvider),
    last: current,
    startDay: space.budgetMonthStartDay,
    count: 36,
    main: space.mainCurrency,
  );
}

/// What the matching transactions moved during [transactionMonths] in the
/// other currencies, which those months leave out.
@riverpod
List<MoneyFlow> uncountedMonthFlows(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return const [];
  return MonthFlow.leftOut(
    ref.watch(transactionMonthsProvider),
    ref.watch(matchingTransactionsProvider),
    startDay: space.budgetMonthStartDay,
  );
}

/// The older transactions that read like [transactionId], newest first.
@riverpod
List<AccountTransaction> previousTransactions(Ref ref, String transactionId) {
  final transactions = ref.watch(transactionsProvider).value ?? [];
  final source = transactions.where((t) => t.id == transactionId).firstOrNull;
  if (source == null) return const [];
  return [
    for (final transaction in transactions)
      if (transaction.id != source.id &&
          transaction.title == source.title &&
          transaction.amount.isNegative == source.amount.isNegative &&
          !transaction.bookedAt.isAfter(source.bookedAt))
        transaction,
  ];
}

/// How many other transactions of the space share the label of
/// [transactionId] and are still sorted automatically.
@riverpod
int identicalAutoCount(Ref ref, String transactionId) => identicalTransactions(
  ref.watch(transactionsProvider).value ?? const [],
  transactionId,
).length;

@riverpod
SplitTransaction splitTransaction(Ref ref) =>
    SplitTransaction(ref.watch(transactionsRepositoryProvider));

@riverpod
CopyCategory copyCategory(Ref ref) =>
    CopyCategory(ref.watch(transactionsRepositoryProvider));
