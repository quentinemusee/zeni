import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The transactions of every visible account, by day.
class TransactionsPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(transactionsControllerProvider.notifier).refresh(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = ref.read(transactionsControllerProvider.notifier);
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final loaded = ref.watch(transactionsProvider).hasValue;
    final days = ref.watch(transactionDaysProvider);
    final filter = ref.watch(transactionFilterStateProvider);
    final toSortOnly = ref.watch(toSortOnlyProvider);
    final toSort = ref.watch(toSortInViewCountProvider);
    final accounts = _syncedAccounts(ref.watch(accountsProvider).value);
    final empty = (ref.watch(transactionsProvider).value ?? []).isEmpty;

    ref.listen(transactionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.transactionsTitle),
        actions: [
          IconButton(
            tooltip: l10n.categoriesTitle,
            icon: const Icon(Icons.category_outlined),
            onPressed: () => const CategoriesRoute().go(context),
          ),
          IconButton(
            tooltip: l10n.rulesTitle,
            icon: const Icon(Icons.rule),
            onPressed: () => const RulesRoute().go(context),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(168),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.transactionsSearch,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) => ref
                      .read(transactionFilterStateProvider.notifier)
                      .set(filter.copyWith(period: null, query: value)),
                ),
                const _PeriodBar(),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: Text(
                          '${l10n.transactionsToSortFilter} '
                          '($toSort)',
                        ),
                        selected: toSortOnly,
                        onSelected: (_) =>
                            ref.read(toSortOnlyProvider.notifier).toggle(),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: const Icon(Icons.account_balance_outlined),
                        label: Text(
                          _accountsLabel(l10n, filter.accountIds, accounts),
                        ),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => const _AccountPicker(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: BankSyncRefreshIndicator(
        onRefresh: controller.sync,
        child: Stack(
          children: [
            if (!loaded)
              const Center(child: CircularProgressIndicator())
            else if (days.isEmpty)
              ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      empty ? l10n.transactionsEmpty : l10n.transactionsNoMatch,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              )
            else
              ListView.builder(
                itemCount: days.length,
                itemBuilder: (context, index) {
                  final day = days[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Text(
                          DateFormat.yMMMMEEEEd(l10n.localeName)
                              .format(day.date),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      for (final transaction in day.transactions)
                        TransactionTile(transaction: transaction),
                    ],
                  );
                },
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

/// The accounts that have transactions: the synced ones.
List<Account> _syncedAccounts(List<Account>? accounts) => [
  for (final account in accounts ?? <Account>[])
    if (!account.isManual) account,
];

String _accountsLabel(
  AppLocalizations l10n,
  Set<String> ids,
  List<Account> accounts,
) {
  if (ids.isEmpty) return l10n.transactionsAllAccounts;
  if (ids.length == 1) {
    final account = accounts.where((a) => a.id == ids.first).firstOrNull;
    if (account != null) return account.name;
  }
  return l10n.transactionsAccountsSelected(ids.length);
}

String _spanLabel(AppLocalizations l10n, PeriodSpan? span) => switch (span) {
  null => l10n.transactionsPeriodAll,
  PeriodSpan.month => l10n.transactionsPeriodMonth,
  PeriodSpan.twoMonths => l10n.transactionsPeriodTwoMonths,
  PeriodSpan.quarter => l10n.transactionsPeriodQuarter,
  PeriodSpan.semester => l10n.transactionsPeriodSemester,
  PeriodSpan.year => l10n.transactionsPeriodYear,
};

String _periodLabel(AppLocalizations l10n, TransactionPeriod? period) {
  if (period == null) return l10n.transactionsPeriodAll;
  String month(BudgetMonth month, {required bool withYear}) =>
      (withYear
              ? DateFormat.yMMMM(l10n.localeName)
              : DateFormat.MMMM(l10n.localeName))
          .format(month.key);
  if (period.span == PeriodSpan.month) {
    return month(period.first, withYear: true);
  }
  return l10n.transactionsPeriodRange(
    month(period.first, withYear: period.first.year != period.last.year),
    month(period.last, withYear: true),
  );
}

/// The period shown, with arrows to move by whole periods and a menu to
/// change its length.
class _PeriodBar extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final span = ref.watch(transactionPeriodSpanProvider);
    final offset = ref.watch(transactionPeriodOffsetProvider);
    final period = ref.watch(shownTransactionPeriodProvider);
    final move = ref.read(transactionPeriodOffsetProvider.notifier);
    return Row(
      children: [
        IconButton(
          tooltip: l10n.transactionsPeriodPrevious,
          icon: const Icon(Icons.chevron_left),
          onPressed: span == null ? null : () => move.move(-1),
        ),
        Expanded(
          // A null value would read as a dismissed menu: wrap the choice.
          child: PopupMenuButton<({PeriodSpan? span})>(
            tooltip: l10n.transactionsPeriodSpan,
            initialValue: (span: span),
            onSelected: (choice) => ref
                .read(transactionPeriodSpanProvider.notifier)
                .set(choice.span),
            itemBuilder: (context) => [
              for (final choice in <PeriodSpan?>[...PeriodSpan.values, null])
                PopupMenuItem(
                  value: (span: choice),
                  child: Text(_spanLabel(l10n, choice)),
                ),
            ],
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    _periodLabel(l10n, period),
                    style: Theme.of(context).textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        if (offset != 0)
          IconButton(
            tooltip: l10n.transactionsPeriodCurrent,
            icon: const Icon(Icons.today),
            onPressed: move.reset,
          ),
        IconButton(
          tooltip: l10n.transactionsPeriodNext,
          icon: const Icon(Icons.chevron_right),
          onPressed: span == null || offset >= 0 ? null : () => move.move(1),
        ),
      ],
    );
  }
}

/// Chooses the accounts shown, one by one or a whole bank at once.
class _AccountPicker extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final accounts = _syncedAccounts(ref.watch(accountsProvider).value);
    final filter = ref.watch(transactionFilterStateProvider);
    final all = {for (final account in accounts) account.id};
    // No choice means every account.
    final chosen = filter.accountIds.isEmpty ? all : filter.accountIds;
    void choose(Set<String> ids) => ref
        .read(transactionFilterStateProvider.notifier)
        .set(
          filter.copyWith(
            period: null,
            accountIds: ids.isEmpty || ids.containsAll(all) ? {} : ids,
          ),
        );
    final banks = <String, List<Account>>{};
    for (final account in accounts) {
      banks
          .putIfAbsent(
            account.institutionName ?? l10n.transactionsAccountsOtherBank,
            () => [],
          )
          .add(account);
    }
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              l10n.transactionsAccountsTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            trailing: TextButton(
              onPressed: filter.accountIds.isEmpty ? null : () => choose({}),
              child: Text(l10n.transactionsAllAccounts),
            ),
          ),
          for (final MapEntry(key: bank, value: members) in banks.entries) ...[
            CheckboxListTile(
              tristate: true,
              title: Text(bank, style: Theme.of(context).textTheme.titleSmall),
              value: members.every((a) => chosen.contains(a.id))
                  ? true
                  : members.any((a) => chosen.contains(a.id))
                  ? null
                  : false,
              onChanged: (_) {
                final ids = {for (final account in members) account.id};
                choose(
                  chosen.containsAll(ids)
                      ? chosen.difference(ids)
                      : chosen.union(ids),
                );
              },
            ),
            for (final account in members)
              CheckboxListTile(
                contentPadding: const EdgeInsets.only(left: 40, right: 16),
                title: Text(account.name),
                value: chosen.contains(account.id),
                onChanged: (selected) => choose(
                  selected ?? false
                      ? chosen.union({account.id})
                      : chosen.difference({account.id}),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One transaction of the list.
class TransactionTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.transaction, super.key});

  /// The transaction.
  final AccountTransaction transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final category = ref.watch(
      categoriesByIdProvider.select((map) => map[transaction.categoryId]),
    );
    final subtitle = [
      if (transaction.isSplit)
        l10n.transactionSplitBadge
      else if (category != null)
        categoryName(l10n, category),
      if (transaction.isPending) l10n.transactionPending,
    ].join(' · ');
    return ListTile(
      leading: CategoryAvatar(category: transaction.isSplit ? null : category),
      title: Text(
        transaction.rawLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(subtitle),
      trailing: Text(
        l10n.formatMoney(transaction.amount),
        style: theme.textTheme.bodyLarge?.copyWith(
          color: transaction.amount.isNegative ? null : Colors.green.shade700,
          fontStyle: transaction.isPending ? FontStyle.italic : null,
        ),
      ),
      onTap: () => showTransactionSheet(context, transaction.id),
    );
  }
}
