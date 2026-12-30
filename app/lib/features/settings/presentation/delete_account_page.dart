import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/files/presentation/export_data.dart';
import 'package:zeni/features/home/presentation/home_providers.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/settings/presentation/settings_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/settle_debt.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// What deleting the account takes away, with the figures of the user, then
/// the way to do it.
class DeleteAccountPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(settingsControllerProvider.notifier);
    final word = l10n.deleteAccountWord;
    final typed = await askText(
      context,
      title: l10n.deleteAccountConfirm,
      label: l10n.deleteAccountType(word),
      action: l10n.delete,
      check: (text) =>
          text.toUpperCase() == word ? null : l10n.deleteAccountType(word),
    );
    if (typed == null) return;
    // The page is gone once it is done: the app shows the way to sign in.
    if (await controller.deleteAccount()) {
      showMessageOn(messenger, l10n.deleteAccountDone);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final deleting = ref.watch(settingsControllerProvider).isLoading;
    final hint = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return PopScope(
      canPop: !deleting,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.deleteAccount)),
        body: deleting
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 24),
                      Text(
                        l10n.deleteAccountRunning,
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.deleteAccountRunningHint,
                        style: hint,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  32,
                ).aboveNavigationBar(context),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
                    child: Text(
                      l10n.deleteAccountIntro,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                  const Card(child: _Losses()),
                  const SizedBox(height: 12),
                  const Card(child: ExportTile()),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    ),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: Text(l10n.deleteAccount),
                    onPressed: () => unawaited(_delete(context, ref)),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.deleteAccountReturn,
                    style: hint,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
      ),
    );
  }
}

/// Everything that goes with the account.
class _Losses extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    final personal = spaces.where((space) => space.isPersonal).firstOrNull;
    final banks = {
      for (final bank in [...?ref.watch(bankConnectionsProvider).value])
        bank.institutionName,
    };
    final accounts = {
      for (final account in [...?ref.watch(cachedAccountsProvider).value])
        if (account.spaceId == personal?.id) account.id: account,
    };
    final transactions = [...?ref.watch(everyTransactionProvider).value]
        .where((transaction) => accounts.containsKey(transaction.accountId));
    final waiting = ref.watch(
      waitingListProvider.select((changes) => changes.length),
    );
    return Column(
      children: [
        if (banks.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: Text(banks.join(', ')),
            subtitle: Text(l10n.deleteAccountBanks),
          ),
        if (accounts.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text(
              l10n.deleteAccountOperations(
                accounts.values.where((account) => !account.isCard).length,
                transactions.length,
              ),
            ),
            subtitle: Text(l10n.deleteAccountOperationsHint),
          ),
        ListTile(
          leading: const Icon(Icons.donut_large_outlined),
          title: Text(l10n.deleteAccountPlans),
          subtitle: Text(l10n.deleteAccountPlansHint),
        ),
        if (waiting > 0)
          ListTile(
            leading: const Icon(waitingIcon),
            title: Text(l10n.deleteWaitingNote(waiting)),
            subtitle: Text(l10n.deleteWaitingHint),
          ),
        for (final space in spaces)
          if (!space.isPersonal) _LeftSpace(space: space),
      ],
    );
  }
}

/// A shared space that goes on without the user, and what they owe there.
class _LeftSpace extends ConsumerWidget {
  const new({required this.space});

  final Space space;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final me = ref.watch(authUserIdProvider);
    final others = [
      for (final member in [
        ...?ref.watch(spaceMembersProvider(space.id)).value,
      ])
        if (member.userId != me) member,
    ];
    final debts = ref.watch(myTransfersProvider(space.id));
    return ListTile(
      isThreeLine: true,
      leading: const Icon(Icons.group_off_outlined),
      title: Text(l10n.deleteAccountGroup(space.name ?? '')),
      subtitle: Text(
        [
          if (others.isEmpty)
            l10n.deleteAccountLastMember
          else
            l10n.deleteAccountGroupHint,
          for (final debt in debts) debtText(context, ref, debt),
          if (debts.isNotEmpty) l10n.deleteAccountDebts,
        ].join('\n'),
      ),
    );
  }
}
