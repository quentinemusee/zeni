import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/files/presentation/exports_controller.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Lets the user save [transactions] as a table, or everything Zeni knows
/// without them, then tells what came of it.
Future<void> exportData(
  BuildContext context,
  WidgetRef ref, {
  List<AccountTransaction>? transactions,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(exportsControllerProvider.notifier);
  final outcome = transactions == null
      ? await controller.saveEverything(l10n)
      : await controller.saveTransactions(l10n, transactions);
  final message = switch (outcome) {
    null => l10n.exportNothing,
    SaveOutcome.saved => l10n.exportDone,
    SaveOutcome.failed => l10n.exportFailed,
    SaveOutcome.cancelled => null,
  };
  if (message != null) showMessageOn(messenger, message);
}

/// The way to save everything Zeni knows about the user.
class ExportTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    leading: const Icon(Icons.file_download_outlined),
    title: Text(context.l10n.exportTitle),
    subtitle: Text(context.l10n.exportHint),
    onTap: () => unawaited(exportData(context, ref)),
  );
}

/// The way to save the operations of an account, for the sheet of its options.
class ExportAccountTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.accountId, required this.run, super.key});

  /// The account.
  final String accountId;

  /// Closes the sheet, then runs an action from the page below.
  final ValueChanged<PageAction> run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactions = ref.watch(accountTransactionsProvider(accountId));
    if (transactions.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.file_download_outlined),
      title: Text(context.l10n.exportTransactions(transactions.length)),
      onTap: () => run(
        (context, ref) => exportData(context, ref, transactions: transactions),
      ),
    );
  }
}
