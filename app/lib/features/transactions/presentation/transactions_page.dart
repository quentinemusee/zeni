import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_blur.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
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
    final toSort = ref.watch(uncategorizedCountProvider);
    final accounts = ref.watch(accountsProvider).value ?? [];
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
          preferredSize: const Size.fromHeight(120),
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
                      .set(
                        TransactionFilter(
                          query: value,
                          accountId: filter.accountId,
                        ),
                      ),
                ),
                const SizedBox(height: 8),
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
                      DropdownButton<String?>(
                        value: filter.accountId,
                        underline: const SizedBox.shrink(),
                        items: [
                          DropdownMenuItem(
                            child: Text(l10n.transactionsAllAccounts),
                          ),
                          for (final account in accounts)
                            if (!account.isManual)
                              DropdownMenuItem(
                                value: account.id,
                                child: Text(account.name),
                              ),
                        ],
                        onChanged: (value) => ref
                            .read(transactionFilterStateProvider.notifier)
                            .set(
                              TransactionFilter(
                                query: filter.query,
                                accountId: value,
                              ),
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
      body: RefreshIndicator(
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
      trailing: BankSyncBlur(
        child: Text(
          l10n.formatMoney(transaction.amount),
          style: theme.textTheme.bodyLarge?.copyWith(
            color: transaction.amount.isNegative ? null : Colors.green.shade700,
            fontStyle: transaction.isPending ? FontStyle.italic : null,
          ),
        ),
      ),
      onTap: () => showTransactionSheet(context, transaction.id),
    );
  }
}
