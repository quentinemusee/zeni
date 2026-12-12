import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Shows the detail of a transaction.
Future<void> showTransactionSheet(BuildContext context, String transactionId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransactionSheet(transactionId: transactionId),
    );

/// The detail of a transaction: its category, which can change, and its
/// parts.
class TransactionSheet extends ConsumerWidget {
  /// Creates the sheet.
  const new({required this.transactionId, super.key});

  /// The transaction shown.
  final String transactionId;

  Future<void> _changeCategory(
    BuildContext context,
    WidgetRef ref,
    AccountTransaction transaction,
  ) async {
    final l10n = context.l10n;
    final categoryId = await pickCategory(
      context,
      transaction.spaceId,
      selectedId: transaction.categoryId,
    );
    if (categoryId == null || !context.mounted) return;
    final identical = ref.read(identicalAutoCountProvider(transaction.id));
    var applyToPast = false;
    if (identical > 0) {
      final answer = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.transactionApplyTitle),
          content: Text(l10n.transactionApplyBody(identical)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.transactionApplyOne),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.transactionApplyAll),
            ),
          ],
        ),
      );
      if (answer == null) return;
      applyToPast = answer;
    }
    final saved = await ref
        .read(transactionsControllerProvider.notifier)
        .setCategory(transaction.id, categoryId, applyToPast: applyToPast);
    if (saved && context.mounted) {
      showMessage(context, l10n.transactionCategorySaved);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final transaction = (ref.watch(transactionsProvider).value ?? [])
        .where((t) => t.id == transactionId)
        .firstOrNull;
    if (transaction == null) return const SizedBox(height: 120);
    final categories = ref.watch(categoriesByIdProvider);
    final category = categories[transaction.categoryId];
    final account = (ref.watch(accountsProvider).value ?? [])
        .where((a) => a.id == transaction.accountId)
        .firstOrNull;
    final splits = transaction.isSplit
        ? ref.watch(transactionSplitsProvider(transaction.id)).value ?? []
        : const <TransactionSplit>[];
    final busy = ref.watch(transactionsControllerProvider).isLoading;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.formatMoney(transaction.amount),
              style: theme.textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              [
                l10n.formatDate(transaction.bookedAt),
                if (transaction.isPending) l10n.transactionPending,
              ].join(' · '),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (transaction.isTransfer)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.transactionTransferNote),
                ),
              ),
            if (transaction.isSplit)
              for (final split in splits)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CategoryAvatar(
                    category: categories[split.categoryId],
                  ),
                  title: Text(
                    categories[split.categoryId] == null
                        ? ''
                        : categoryName(l10n, categories[split.categoryId]!),
                  ),
                  trailing: Text(l10n.formatMoney(split.amount)),
                )
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CategoryAvatar(category: category),
                title: Text(l10n.transactionCategory),
                subtitle: Text(
                  category == null ? '' : categoryName(l10n, category),
                ),
                trailing: const Icon(Icons.edit_outlined),
                enabled: !busy,
                onTap: () => _changeCategory(context, ref, transaction),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(l10n.transactionAccount),
              subtitle: Text(account?.name ?? ''),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notes),
              title: Text(l10n.transactionBankLabel),
              subtitle: SelectableText(transaction.rawLabel),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      SplitRoute(transactionId: transaction.id).go(context);
                    },
              icon: const Icon(Icons.call_split),
              label: Text(l10n.transactionSplitAction),
            ),
          ],
        ),
      ),
    );
  }
}
