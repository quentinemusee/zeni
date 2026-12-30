import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/accounts_overview.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/account_options.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';
import 'package:zeni/features/accounts/presentation/consent_banner.dart';
import 'package:zeni/features/accounts/presentation/net_worth_card.dart';
import 'package:zeni/features/late_changes/presentation/figures_without.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// What the space owns: the net worth, the way to every operation, then
/// each account, which opens its own operations.
class AccountsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final loaded = ref.watch(accountsProvider).hasValue;
    final known = ref.watch(accountsKnownProvider).value ?? false;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final cards = ref.watch(cardsProvider).value ?? const [];
    final connections = ref.watch(bankConnectionsProvider).value ?? const [];
    final now = ref.watch(clockProvider);
    final groups = groupAccountsByKind(accounts);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.accountsTitle),
        actions: [
          IconButton(
            tooltip: l10n.accountsAdd,
            icon: const Icon(Icons.add),
            onPressed: () => unawaited(addAccount(context)),
          ),
        ],
      ),
      body: BankSyncRefreshIndicator(
        onRefresh: ref.read(appSyncProvider.notifier).syncBanks,
        child: ListView(
          key: const PageStorageKey('accounts'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            for (final connection in connections)
              if (connection.consentState(now) != ConsentState.valid)
                ConsentBanner(connection: connection),
            if (accounts.isEmpty && loaded && !known)
              const WaitingForSync()
            else if (accounts.isEmpty && loaded)
              EmptyState(
                icon: Icons.account_balance_outlined,
                title: l10n.accountsEmpty,
                action: l10n.accountsLinkBank,
                onAction: () =>
                    unawaited(openForm(context, const InstitutionsRoute())),
              )
            else if (accounts.isNotEmpty) ...[
              const NetWorthCard(),
              FiguresWithout(
                spaceId: ref.watch(currentSpaceProvider).value?.id,
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              const SizedBox(height: 12),
              const AllTransactionsTile(),
              for (final MapEntry(key: kind, value: group)
                  in groups.entries) ...[
                SectionHeader(title: kind.groupLabel(l10n)),
                Card(
                  child: Column(
                    children: [
                      for (final account in group)
                        AccountTile(account: account),
                      for (final card in cards)
                        if (card.kind == kind) AccountTile(account: card),
                    ],
                  ),
                ),
              ],
              if (groups.keys.any((kind) => kind != AccountKind.checking))
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(
                    l10n.netWorthBudgetNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => unawaited(addAccount(context)),
                icon: const Icon(Icons.add),
                label: Text(l10n.accountsAdd),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The way to the operations of every account, mixed.
class AllTransactionsTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final count = ref.watch(accountsWithOperationsProvider).length;
    if (count == 0) return const SizedBox.shrink();
    return Card(
      color: scheme.primaryContainer,
      child: ListTile(
        iconColor: scheme.onPrimaryContainer,
        textColor: scheme.onPrimaryContainer,
        leading: const Icon(Icons.receipt_long_outlined),
        title: Text(l10n.allTransactions),
        subtitle: Text(l10n.allTransactionsHint(count)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showAllTransactions(context, ref),
      ),
    );
  }
}

/// Shows the operations of every account, without any filter left from
/// before.
void showAllTransactions(BuildContext context, WidgetRef ref) {
  ref.read(transactionFilterStateProvider.notifier).reset();
  const TransactionsRoute().go(context);
}

/// An account of the list, which opens its page; a payment card tells what
/// it spent, as its balance means nothing.
class AccountTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.account, super.key});

  /// The account.
  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final updated = account.isManual ? account.balanceAt : null;
    final details = [
      ?account.institutionName,
      ?account.ibanEnd,
      if (updated != null) l10n.accountUpdatedOn(l10n.formatDate(updated)),
    ].join(' · ');
    // A card has no balance of its own; its operations may all be on the
    // account it debits.
    final spent = account.isCard
        ? ref.watch(accountSpentThisMonthProvider(account.id))
        : null;
    return ListTile(
      leading: Icon(account.isCard ? Icons.credit_card : account.kind.icon),
      title: Text(account.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: details.isEmpty ? null : Text(details),
      trailing: spent != null
          ? spent.isZero
                ? null
                : Text(
                    l10n.accountSpentThisMonth(context.money(spent)),
                    style: muted,
                  )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                WaitingMark(
                  account.id,
                  padding: const EdgeInsetsDirectional.only(end: 6),
                ),
                Text(
                  context.money(account.expectedBalance ?? account.balance),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
      onTap: () => unawaited(openAccount(context, account.id)),
    );
  }
}
