import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/month_bars.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/files/presentation/export_data.dart';
import 'package:zeni/features/home/presentation/upcoming.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/money_flow.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/presentation/transaction_filters.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_sliver.dart';

/// The transactions of every account together: search, months, then the
/// list, newest first.
class TransactionsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  /// About where the list starts, under what filters it.
  static const _listTop = 240.0;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Another list starts from its top, but what the user is touching stays
    // under their finger.
    ref.listen(transactionFilterStateProvider, (previous, next) {
      if (!_scroll.hasClients) return;
      if (_scroll.offset > _listTop || previous?.text != next.text) {
        _scroll.jumpTo(0);
      }
    });
    final loaded = ref.watch(transactionsProvider).hasValue;
    final none = ref.watch(transactionsProvider).value?.isEmpty ?? true;
    final shown = ref.watch(transactionsInViewProvider);
    final filter = ref.watch(transactionFilterStateProvider);
    final toSort = ref.watch(shownToSortProvider).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshPlaceholders(
          onRefresh: ref.read(appSyncProvider.notifier).syncBanks,
          child: CustomScrollView(
            key: const PageStorageKey('transactions'),
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              const SliverAppBar(
                pinned: true,
                toolbarHeight: 72,
                titleSpacing: 16,
                title: _SearchField(),
              ),
              if (!loaded)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (none)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: l10n.transactionsEmpty,
                  ),
                )
              else ...[
                const SliverToBoxAdapter(child: _QueryChips()),
                const SliverToBoxAdapter(child: _FilterChips()),
                const SliverToBoxAdapter(child: _Months()),
                const SliverToBoxAdapter(child: _PeriodHeader()),
                if (filter.choice == TransactionChoice.toSort && toSort > 0)
                  SliverToBoxAdapter(child: _QuickSortCard(count: toSort)),
                if (!filter.looksEverywhere &&
                    filter.accountIds.isEmpty &&
                    filter.offset == 0)
                  SliverToBoxAdapter(
                    child: UpcomingSection(
                      incoming: switch (filter.choice) {
                        TransactionChoice.income => true,
                        TransactionChoice.spending => false,
                        _ => null,
                      },
                    ),
                  ),
                if (shown.isEmpty)
                  SliverToBoxAdapter(
                    child:
                        filter.choice == TransactionChoice.toSort && toSort == 0
                        ? EmptyState(
                            icon: Icons.done_all,
                            title: l10n.sortNothing,
                          )
                        : EmptyState(
                            icon: Icons.search_off,
                            title: l10n.transactionsNoMatch,
                          ),
                  )
                else
                  TransactionsSliver(transactions: shown),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum _MenuEntry { categories, rules, export }

class _SearchField extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  late final _text = TextEditingController(
    text: ref.read(transactionFilterStateProvider).text,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Another page may ask for a search, and a chip changes it.
    ref.listen(transactionFilterStateProvider.select((filter) => filter.text), (
      _,
      text,
    ) {
      if (text != _text.text) _text.text = text;
    });
    final searching = ref.watch(
      transactionFilterStateProvider.select((filter) => filter.isSearching),
    );
    final state = ref.read(transactionFilterStateProvider.notifier);
    final shown = ref.watch(
      transactionsInViewProvider.select((shown) => shown.length),
    );
    return TextField(
      controller: _text,
      onChanged: state.search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: l10n.transactionsSearch,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (searching)
              IconButton(
                tooltip: l10n.transactionsSearchClear,
                icon: const Icon(Icons.close),
                onPressed: () => state.search(''),
              ),
            PopupMenuButton<_MenuEntry>(
              onSelected: (entry) => unawaited(switch (entry) {
                _MenuEntry.categories => const CategoriesRoute().push<void>(
                  context,
                ),
                _MenuEntry.rules => const RulesRoute().push<void>(context),
                _MenuEntry.export => exportData(
                  context,
                  ref,
                  transactions: ref.read(transactionsInViewProvider),
                ),
              }),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _MenuEntry.categories,
                  child: ListTile(
                    leading: const Icon(Icons.category_outlined),
                    title: Text(l10n.categoriesTitle),
                  ),
                ),
                PopupMenuItem(
                  value: _MenuEntry.rules,
                  child: ListTile(
                    leading: const Icon(Icons.rule),
                    title: Text(l10n.rulesTitle),
                  ),
                ),
                if (shown > 0)
                  PopupMenuItem(
                    value: _MenuEntry.export,
                    child: ListTile(
                      leading: const Icon(Icons.file_download_outlined),
                      title: Text(l10n.exportTransactions(shown)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// How the app read the search; removing a chip rewrites it.
class _QueryChips extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(transactionQueryProvider);
    if (query.parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        spacing: 8,
        children: [
          for (final part in query.parts)
            InputChip(
              label: Text(queryPartLabel(context, part)),
              onDeleted: () => ref
                  .read(transactionFilterStateProvider.notifier)
                  .search(query.without(part)),
            ),
        ],
      ),
    );
  }
}

class _FilterChips extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final filter = ref.watch(transactionFilterStateProvider);
    final state = ref.read(transactionFilterStateProvider.notifier);
    final accounts = ref.watch(accountsWithOperationsProvider);
    final toSort = ref.watch(shownToSortProvider).length;
    Widget choice(TransactionChoice choice, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: filter.choice == choice,
        onSelected: (_) => state.choose(choice),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          if (accounts.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(accountsLabel(l10n, filter.accountIds, accounts)),
                    const Icon(Icons.arrow_drop_down, size: 20),
                  ],
                ),
                selected: filter.accountIds.isNotEmpty,
                showCheckmark: false,
                onSelected: (_) => unawaited(
                  showSheet<void>(
                    context,
                    builder: (_) => const AccountPicker(),
                  ),
                ),
              ),
            ),
          if (toSort > 0 || filter.choice == TransactionChoice.toSort)
            choice(
              TransactionChoice.toSort,
              l10n.transactionsToSortCount(toSort),
            ),
          choice(TransactionChoice.spending, l10n.flowSpending),
          choice(TransactionChoice.income, l10n.flowIncome),
        ],
      ),
    );
  }
}

/// The months of what is shown: compares them, and chooses one.
class _Months extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = ref.watch(transactionMonthsProvider);
    if (months.length < 2) return const SizedBox(height: 8);
    final l10n = context.l10n;
    final filter = ref.watch(transactionFilterStateProvider);
    final period = ref.watch(shownTransactionPeriodProvider);
    final today = ref.watch(clockProvider);
    final spent = months.fold(0, (sum, m) => sum + m.flow.outgoing.cents);
    final earned = months.fold(0, (sum, m) => sum + m.flow.incoming.cents);
    // A search for a salary compares what came in.
    final income =
        filter.choice == TransactionChoice.income ||
        (filter.isSearching && earned > spent);
    Money amount(MonthFlow month) =>
        income ? month.flow.incoming : month.flow.outgoing;
    final others = [
      for (final flow in ref.watch(uncountedMonthFlowsProvider))
        if (income ? flow.incoming : flow.outgoing case final amount
            when !amount.isZero)
          context.money(amount),
    ];
    final theme = Theme.of(context);
    final bars = MonthBars(
      months: [
        for (final month in months)
          MonthBar(
            label: l10n.formatShortMonth(month.month.key),
            value: amount(month).cents,
            semanticLabel: income
                ? '${l10n.formatMonth(month.month.key, today).capitalized}, '
                      '${l10n.flowIn} ${context.money(amount(month))}'
                : l10n.transactionsMonthSpent(
                    l10n.formatMonth(month.month.key, today).capitalized,
                    context.money(amount(month)),
                  ),
            selected: period?.contains(month.month) ?? filter.span == null,
          ),
      ],
      onTap: (index) => ref
          .read(transactionFilterStateProvider.notifier)
          .showMonth(months[index].month),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: others.isEmpty
          ? bars
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                bars,
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    l10n.monthsInOneCurrency(
                      amount(months.first).currency.code,
                      others.join(', '),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The period shown, with arrows to move by whole periods and a menu to
/// change its length, and what moved during it.
class _PeriodHeader extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final filter = ref.watch(transactionFilterStateProvider);
    final period = ref.watch(shownTransactionPeriodProvider);
    final shown = ref.watch(transactionsInViewProvider);
    final flows = MoneyFlow.each(shown, main: ref.watch(mainCurrencyProvider));
    final state = ref.read(transactionFilterStateProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                // A null value would read as a dismissed menu: wrap the
                // choice.
                child: PopupMenuButton<({PeriodSpan? span})>(
                  tooltip: l10n.transactionsPeriodSpan,
                  initialValue: (span: filter.span),
                  onSelected: (choice) => state.showSpan(choice.span),
                  itemBuilder: (context) => [
                    for (final choice in <PeriodSpan?>[
                      ...PeriodSpan.values,
                      null,
                    ])
                      PopupMenuItem(
                        value: (span: choice),
                        child: Text(spanLabel(l10n, choice)),
                      ),
                  ],
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            periodLabel(l10n, period, ref.watch(clockProvider)),
                            style: theme.textTheme.titleLarge,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ),
              if (filter.span != null) ...[
                IconButton(
                  tooltip: l10n.transactionsPeriodPrevious,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => state.move(-1),
                ),
                IconButton(
                  tooltip: l10n.transactionsPeriodNext,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: filter.offset >= 0 ? null : () => state.move(1),
                ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final flow in flows)
                  FlowTotals(incoming: flow.incoming, outgoing: flow.outgoing),
                Text(
                  l10n.transactionsCount(shown.length),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The way to sort them all in a few taps.
class _QuickSortCard extends ConsumerWidget {
  const new({required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The month shown, or everything when the page shows more than a month.
    final month = switch (ref.watch(shownTransactionPeriodProvider)) {
      TransactionPeriod(span: PeriodSpan.month, :final first) => DateTime(
        first.year,
        first.month,
      ),
      _ => null,
    };
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: scheme.primaryContainer,
      child: ListTile(
        iconColor: scheme.onPrimaryContainer,
        textColor: scheme.onPrimaryContainer,
        leading: const Icon(Icons.bolt),
        title: Text(l10n.sortTitle),
        subtitle: Text(l10n.todoSortHint),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(
          openForm(context, QuickSortRoute(month: month), keeps: 'sort'),
        ),
      ),
    );
  }
}
