import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/accounts_overview.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/balance_amount.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/accounts/presentation/open_consent.dart';
import 'package:zeni/features/sharing/presentation/account_sharing_tiles.dart';

/// The accounts, grouped by kind, with the bank links to renew.
class AccountsPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends ConsumerState<AccountsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(ref.read(accountsControllerProvider.notifier).refresh()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final connections = ref.watch(bankConnectionsProvider).value ?? const [];
    final netWorth = ref.watch(netWorthProvider).value;
    final now = ref.watch(clockProvider);
    final controller = ref.read(accountsControllerProvider.notifier);
    final busy = ref.watch(accountsControllerProvider).isLoading;

    ref.listen(accountsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    final connectionsById = {
      for (final connection in connections) connection.id: connection,
    };
    final toRenew = connections
        .where((c) => c.consentState(now) != ConsentState.valid)
        .toList();
    final groups = groupAccountsByKind(accounts);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.accountsTitle),
        actions: [
          IconButton(
            tooltip: l10n.netWorthTitle,
            icon: const Icon(Icons.pie_chart_outline),
            onPressed: () => const NetWorthRoute().go(context),
          ),
        ],
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddSheet(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.accountsAdd),
      ),
      body: BankSyncRefreshIndicator(
        onRefresh: controller.sync,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (final connection in toRenew)
              _ConsentBanner(
                connection: connection,
                now: now,
                onReconnect: () => openConsent(
                  context,
                  controller,
                  Institution(
                    name: connection.institutionName,
                    country: connection.institutionCountry,
                  ),
                  connectionId: connection.id,
                ),
              ),
            if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  l10n.accountsEmpty,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            for (final MapEntry(key: kind, value: group) in groups.entries) ...[
              _GroupHeader(
                title: kind.groupLabel(l10n),
                line: netWorth?.line(kind),
              ),
              for (final account in group)
                _AccountTile(
                  account: account,
                  connection: account.connectionId == null
                      ? null
                      : connectionsById[account.connectionId],
                  onTap: () => _showAccountSheet(
                    context,
                    account,
                    account.connectionId == null
                        ? null
                        : connectionsById[account.connectionId],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _showAddSheet(BuildContext context) {
    final l10n = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.account_balance_outlined),
              title: Text(l10n.accountsLinkBank),
              subtitle: Text(l10n.accountsLinkBankHint),
              onTap: () {
                Navigator.of(sheetContext).pop();
                const InstitutionsRoute().go(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.accountsAddManual),
              subtitle: Text(l10n.accountsAddManualHint),
              onTap: () {
                Navigator.of(sheetContext).pop();
                const ManualAccountRoute().go(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showAccountSheet(
    BuildContext context,
    Account account,
    BankConnection? connection,
  ) {
    final l10n = context.l10n;
    final controller = ref.read(accountsControllerProvider.notifier);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: Text(l10n.accountChangeKind),
              subtitle: Text(account.kind.label(l10n)),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final kind = await _pickKind(context, account.kind);
                if (kind != null && kind != account.kind) {
                  await controller.setKind(account.id, kind);
                }
              },
            ),
            if (account.isManual) ...[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(l10n.accountEdit),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  ManualAccountRoute(id: account.id).go(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(l10n.delete),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  if (await _confirm(
                    context,
                    l10n.accountDeleteConfirm(account.name),
                    l10n.delete,
                  )) {
                    await controller.deleteManual(account.id);
                  }
                },
              ),
            ],
            AccountSharingTiles(
              account: account,
              close: () => Navigator.of(sheetContext).pop(),
            ),
            if (connection != null)
              ListTile(
                leading: const Icon(Icons.link_off),
                title: Text(l10n.bankUnlink),
                subtitle: Text(connection.institutionName),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  if (await _confirm(
                    context,
                    l10n.bankUnlinkConfirm(connection.institutionName),
                    l10n.bankUnlink,
                  )) {
                    await controller.unlink(connection.id);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<AccountKind?> _pickKind(BuildContext context, AccountKind current) {
    final l10n = context.l10n;
    return showDialog<AccountKind>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.accountChangeKind),
        children: [
          RadioGroup<AccountKind>(
            groupValue: current,
            onChanged: (kind) => Navigator.of(dialogContext).pop(kind),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final kind in AccountKind.values)
                  RadioListTile<AccountKind>(
                    value: kind,
                    title: Text(kind.label(l10n)),
                    secondary: Icon(kind.icon),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(
    BuildContext context,
    String message,
    String action,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

class _GroupHeader extends StatelessWidget {
  const new({required this.title, this.line});

  final String title;
  final NetWorthLine? line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.primary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: style)),
          if (line != null)
            BalanceAmount(
              balance: line!.balance,
              expected: line!.expectedBalance,
              style: style,
            ),
        ],
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const new({required this.account, required this.onTap, this.connection});

  final Account account;
  final BankConnection? connection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final details = [?account.institutionName, ?account.ibanMasked].join(' · ');
    final balanceAt = account.balanceAt;
    final status = account.isManual
        ? (balanceAt == null
              ? null
              : l10n.accountUpdatedOn(l10n.formatDate(balanceAt)))
        : (connection == null
              ? null
              : l10n.consentValidUntil(
                  l10n.formatDate(connection!.consentExpiresAt),
                ));
    return ListTile(
      leading: Icon(account.kind.icon),
      title: Text(account.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (details.isNotEmpty) Text(details),
          if (status != null) Text(status, style: theme.textTheme.bodySmall),
        ],
      ),
      trailing: BalanceAmount(
        balance: account.balance,
        expected: account.expectedBalance,
        style: theme.textTheme.titleMedium,
      ),
      onTap: onTap,
    );
  }
}

class _ConsentBanner extends StatelessWidget {
  const new({
    required this.connection,
    required this.now,
    required this.onReconnect,
  });

  final BankConnection connection;
  final DateTime now;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final expired = connection.consentState(now) == ConsentState.expired;
    final text = expired
        ? l10n.consentExpired(connection.institutionName)
        : l10n.consentExpiringSoon(
            connection.institutionName,
            connection.daysLeft(now),
          );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: expired
          ? theme.colorScheme.errorContainer
          : theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onReconnect,
                child: Text(l10n.reconnect),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
