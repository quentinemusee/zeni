import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/sharing/presentation/account_sharing_tiles.dart';

/// Asks how to add an account, and starts it.
Future<void> addAccount(BuildContext context) async {
  if (ReadOnly.refuses(context)) return;
  final l10n = context.l10n;
  final bank = await showSheet<bool>(
    context,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        ListTile(
          leading: const Icon(Icons.account_balance_outlined),
          title: Text(l10n.accountsLinkBank),
          subtitle: Text(l10n.accountsLinkBankHint),
          onTap: () => Navigator.of(context).pop(true),
        ),
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: Text(l10n.accountsAddManual),
          subtitle: Text(l10n.accountsAddManualHint),
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
    ),
  );
  if (bank == null || !context.mounted) return;
  await (bank
      ? openForm(context, const InstitutionsRoute())
      : openForm(context, const ManualAccountRoute()));
}

/// Shows what can be done with [account].
Future<void> showAccountOptions(
  BuildContext context,
  WidgetRef ref,
  Account account,
) async {
  if (ReadOnly.refuses(context)) return;
  final action = await showSheet<PageAction>(
    context,
    builder: (_) => _AccountOptions(account: account),
  );
  if (action != null && context.mounted) await action(context, ref);
}

class _AccountOptions extends ConsumerWidget {
  const new({required this.account});

  final Account account;

  Future<void> _changeKind(BuildContext context, WidgetRef ref) async {
    final kind = await _pickKind(context, account.kind);
    if (kind == null || kind == account.kind || !context.mounted) return;
    await ref
        .read(accountsControllerProvider.notifier)
        .setKind(account.id, kind);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await confirmAction(
      context,
      l10n.accountDeleteConfirm(account.name),
      l10n.delete,
    );
    if (!confirmed || !context.mounted) return;
    await ref
        .read(accountsControllerProvider.notifier)
        .deleteManual(account.id);
  }

  Future<void> _unlink(
    BuildContext context,
    WidgetRef ref,
    BankConnection connection,
  ) async {
    final l10n = context.l10n;
    final confirmed = await confirmAction(
      context,
      l10n.bankUnlinkConfirm(connection.institutionName),
      l10n.bankUnlink,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(accountsControllerProvider.notifier).unlink(connection.id);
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final connection =
        (ref.watch(bankConnectionsProvider).value ?? const <BankConnection>[])
            .where((connection) => connection.id == account.connectionId)
            .firstOrNull;
    void run(PageAction action) => Navigator.of(context).pop(action);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        ListTile(
          leading: const Icon(Icons.category_outlined),
          title: Text(l10n.accountChangeKind),
          subtitle: Text(account.kind.label(l10n)),
          onTap: () => run(_changeKind),
        ),
        if (account.isManual)
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(l10n.accountEdit),
            onTap: () => run(
              (context, _) =>
                  openForm(context, ManualAccountRoute(id: account.id)),
            ),
          ),
        AccountSharingTiles(account: account, run: run),
        if (account.isManual)
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(l10n.delete),
            onTap: () => run(_delete),
          ),
        if (connection != null)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: Text(l10n.bankUnlink),
            subtitle: Text(connection.institutionName),
            onTap: () =>
                run((context, ref) => _unlink(context, ref, connection)),
          ),
      ],
    );
  }
}
