import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/files/presentation/imports_controller.dart';
import 'package:zeni/features/files/presentation/imports_providers.dart';

/// Offers to bring a file in, once the server can take it.
class ImportFileTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.onTap, super.key});

  /// Starts the import.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(lastImportsProvider).value == null
      ? const SizedBox.shrink()
      : ListTile(
          leading: const Icon(Icons.upload_file_outlined),
          title: Text(context.l10n.importTitle),
          subtitle: Text(context.l10n.importHint),
          onTap: onTap,
        );
}

/// What files do for [account], for the sheet of its options: bringing one
/// in, and taking the last one back.
class ImportTiles extends ConsumerWidget {
  /// Creates the tiles.
  const new({required this.account, required this.run, super.key});

  /// The account.
  final Account account;

  /// Closes the sheet, then runs an action from the page below.
  final ValueChanged<PageAction> run;

  static Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    AccountImport last,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(importsControllerProvider.notifier);
    if (!await confirmAction(
      context,
      l10n.importRemoveConfirm(last.addedCount),
      l10n.importRemoveAction,
    )) {
      return;
    }
    if (await controller.undo(last.id)) {
      showMessageOn(messenger, l10n.importUndone);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (!ref.watch(canImportProvider(account.id))) {
      return const SizedBox.shrink();
    }
    final last = ref.watch(lastImportsProvider).value?[account.id];
    return Column(
      children: [
        ImportFileTile(
          onTap: () => run(
            (context, _) =>
                openForm(context, ImportRoute(accountId: account.id)),
          ),
        ),
        if (last != null)
          ListTile(
            leading: const Icon(Icons.undo),
            title: Text(l10n.importRemove(l10n.formatDate(last.importedAt))),
            subtitle: Text(l10n.importRemoveHint(last.addedCount)),
            onTap: () => run((context, ref) => _remove(context, ref, last)),
          ),
      ],
    );
  }
}
