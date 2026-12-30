import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/balance_curve.dart';
import 'package:zeni/core/ui/closes_when_gone.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/balance_history.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/account_options.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';
import 'package:zeni/features/contributions/presentation/contributions_card.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/files/presentation/imports_providers.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_sliver.dart';

/// One account: its balance, how it moved lately, and its operations. The
/// other accounts are one tap away.
class AccountPage extends ConsumerStatefulWidget {
  /// Creates the page, opened on [accountId].
  const new({required this.accountId, super.key});

  /// The account shown first.
  final String accountId;

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  late String _accountId = widget.accountId;
  TransactionChoice _choice = TransactionChoice.all;

  @override
  void didUpdateWidget(AccountPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accountId != widget.accountId) {
      _accountId = widget.accountId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final account = ref.watch(shownAccountProvider(_accountId));
    final others = [
      ...?ref.watch(accountsProvider).value,
      ...?ref.watch(cardsProvider).value,
    ];
    final withOperations = ref
        .watch(accountsWithOperationsProvider)
        .any((other) => other.id == _accountId);
    final transactions = ref.watch(
      accountTransactionsProvider(_accountId, choice: _choice),
    );
    return ClosesWhenGone(
      exists: account == null && ref.watch(accountsProvider).isLoading
          ? null
          : account != null,
      child: Scaffold(
        appBar: AppBar(
          title: Text(account?.name ?? l10n.accountsTitle),
          actions: [
            if (account != null && !account.isCard)
              IconButton(
                tooltip: l10n.accountOptions,
                icon: const Icon(Icons.more_vert),
                onPressed: () =>
                    unawaited(showAccountOptions(context, ref, account)),
              ),
          ],
        ),
        body: BankSyncRefreshIndicator(
          onRefresh: ref.read(appSyncProvider.notifier).syncBanks,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (others.length > 1)
                SliverToBoxAdapter(
                  child: _AccountChips(
                    accounts: others,
                    selected: _accountId,
                    onSelected: (id) => setState(() => _accountId = id),
                  ),
                ),
              if (account == null)
                SliverToBoxAdapter(
                  child: ref.watch(accountsProvider).isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : EmptyState(
                          icon: Icons.account_balance_outlined,
                          title: l10n.accountNotFound,
                        ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: _Balance(key: ValueKey(_accountId), account: account),
                ),
                if (ref
                    .watch(jointAccountsProvider)
                    .any((joint) => joint.id == account.id))
                  const SliverToBoxAdapter(
                    child: ContributionsCard(
                      margin: EdgeInsets.fromLTRB(16, 0, 16, 12),
                    ),
                  ),
                if (withOperations) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final (choice, label) in [
                            (TransactionChoice.all, l10n.flowAll),
                            (TransactionChoice.spending, l10n.flowSpending),
                            (TransactionChoice.income, l10n.flowIncome),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _choice == choice,
                              onSelected: (_) =>
                                  setState(() => _choice = choice),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (transactions.isEmpty)
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: l10n.accountNoTransactions,
                        text: _choice == TransactionChoice.all
                            ? l10n.accountNoTransactionsHelp
                            : null,
                      ),
                    )
                  else
                    TransactionsSliver(
                      transactions: transactions,
                      showAccounts: false,
                      transfers: true,
                    ),
                ] else if (account.isManual) ...[
                  // Its operations may come from the cache in an instant.
                  if (ref.watch(transactionsProvider).hasValue)
                    SliverToBoxAdapter(child: _NoOperations(account: account)),
                ] else
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.visibility_off_outlined,
                      title: l10n.accountBalanceOnly,
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 32)
                      .aboveNavigationBar(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A manual account without operations: its balance only moves by hand, unless
/// a file of the bank brings some.
class _NoOperations extends ConsumerWidget {
  const new({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Column(
      children: [
        EmptyState(
          icon: Icons.edit_note,
          title: l10n.accountManualHelp,
          action: l10n.accountUpdateBalance,
          onAction: () => unawaited(
            openForm(
              context,
              ManualAccountRoute(id: account.id),
              keeps: 'balance',
            ),
          ),
        ),
        if (ref.watch(canImportProvider(account.id)))
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: Text(l10n.importTitle),
              subtitle: Text(l10n.importHint),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(
                openForm(context, ImportRoute(accountId: account.id)),
              ),
            ),
          ),
      ],
    );
  }
}

/// The accounts side by side, to go from one to another.
class _AccountChips extends StatefulWidget {
  const new({
    required this.accounts,
    required this.selected,
    required this.onSelected,
  });

  final List<Account> accounts;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  State<_AccountChips> createState() => _AccountChipsState();
}

class _AccountChipsState extends State<_AccountChips> {
  final GlobalKey _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The account opened may be the last one of the row.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selected.currentContext;
      if (chip != null) Scrollable.ensureVisible(chip, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        for (final account in widget.accounts)
          Padding(
            key: account.id == widget.selected ? _selected : null,
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(account.name),
              selected: account.id == widget.selected,
              showCheckmark: false,
              onSelected: (_) => widget.onSelected(account.id),
            ),
          ),
      ],
    ),
  );
}

/// The balance of an account and how it moved; a finger on the curve reads
/// the balance of any day.
class _Balance extends ConsumerStatefulWidget {
  const new({required this.account, super.key});

  final Account account;

  @override
  ConsumerState<_Balance> createState() => _BalanceState();
}

class _BalanceState extends ConsumerState<_Balance> {
  int? _read;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final account = widget.account;
    final today = ref.watch(clockProvider);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final amountStyle = theme.textTheme.displaySmall?.copyWith(
      fontWeight: FontWeight.w600,
    );

    if (account.isCard) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.accountSpentThisMonth(
                context.money(
                  ref.watch(accountSpentThisMonthProvider(account.id)),
                ),
              ),
              style: theme.textTheme.headlineSmall,
            ),
            if (account.institutionName != null)
              Text(account.institutionName!, style: muted),
          ],
        ),
      );
    }

    final history = balanceHistory(
      account,
      ref.watch(accountTransactionsProvider(account.id)),
      today: today,
    );
    final read = _read;
    final day = read == null || read >= history.length ? null : history[read];
    final expected = account.expectedBalance;
    final balance = day?.balance ?? expected ?? account.balance;
    final connection =
        (ref.watch(bankConnectionsProvider).value ?? const <BankConnection>[])
            .where((connection) => connection.id == account.connectionId)
            .firstOrNull;
    final updated = account.balanceAt;
    final details = day != null
        ? l10n.formatDay(day.date, today).capitalized
        : expected != null && expected != account.balance
        ? l10n.accountBookedHelp(context.money(account.balance))
        : account.isManual && updated != null
        ? l10n.accountUpdatedOn(l10n.formatDate(updated))
        : [?account.institutionName, ?account.ibanMasked].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              context.money(balance),
              style: balance.isNegative
                  ? amountStyle?.copyWith(color: theme.colorScheme.error)
                  : amountStyle,
            ),
          ),
          Text(details, style: muted),
          if (history.length > 1 && !AmountPrivacy.of(context)) ...[
            const SizedBox(height: 16),
            BalanceCurve(
              cents: [for (final day in history) day.balance.cents],
              onRead: (index) => setState(() => _read = index),
              semanticLabel: l10n.accountCurve(
                history.length,
                l10n.formatMoney(history.first.balance),
                l10n.formatMoney(history.last.balance),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.formatShortDate(history.first.date),
                  style: theme.textTheme.labelSmall,
                ),
                Text(l10n.dayToday, style: theme.textTheme.labelSmall),
              ],
            ),
          ],
          if (connection != null) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (connection.lastSyncedAt case final synced?)
                  l10n.accountSyncedOn(l10n.formatDate(synced)),
                l10n.consentValidUntil(
                  l10n.formatDate(connection.consentExpiresAt),
                ),
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
