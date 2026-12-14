import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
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

/// The detail of a transaction: its category, which can change, its parts
/// and its shared part.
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

  Future<void> _changeProvision(
    BuildContext context,
    WidgetRef ref,
    String? linkedId,
  ) async {
    final l10n = context.l10n;
    final provisions = ref.read(provisionsProvider).value ?? const [];
    final picked = await showModalBottomSheet<({String? id})>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (linkedId != null)
              ListTile(
                leading: const Icon(Icons.link_off),
                title: Text(l10n.transactionUnlinkProvision),
                onTap: () => Navigator.of(context).pop((id: null)),
              ),
            for (final provision in provisions)
              ListTile(
                leading: Icon(
                  provision.id == linkedId
                      ? Icons.check
                      : Icons.event_repeat_outlined,
                ),
                title: Text(provision.name),
                trailing: Text(l10n.formatMoney(provision.amount)),
                onTap: () => Navigator.of(context).pop((id: provision.id)),
              ),
          ],
        ),
      ),
    );
    if (picked == null || picked.id == linkedId || !context.mounted) return;
    await ref
        .read(provisionsControllerProvider.notifier)
        .link(transactionId, picked.id);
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
    final account = (ref.watch(cachedAccountsProvider).value ?? [])
        .where((a) => a.id == transaction.accountId)
        .firstOrNull;
    final splits = transaction.isSplit || transaction.isShared
        ? ref.watch(transactionSplitsProvider(transaction.id)).value ?? []
        : const <TransactionSplit>[];
    final me = ref.watch(authUserIdProvider).value;
    final personal = ref.watch(personalSpaceProvider).value;
    // The groups an expense can be shared with.
    ref.watch(spacesProvider);
    // Another member's expense: only its shared part shows.
    final othersExpense = transaction.isShared && transaction.paidBy != me;
    final expense = ref.watch(sharedExpensesByIdProvider)[transaction.id];
    final personalAmount = expense == null
        ? null
        : transaction.amount - expense.amount;
    final personalSplit = splits
        .where((s) => categories[s.categoryId]?.spaceId == transaction.spaceId)
        .firstOrNull;
    final shareable =
        account != null &&
        personal != null &&
        canShare(
          transaction,
          accountKind: account.kind,
          accountSpaceId: account.spaceId,
          personalSpaceId: personal.id,
        );
    final busy =
        ref.watch(transactionsControllerProvider).isLoading ||
        ref.watch(sharedExpensesControllerProvider).isLoading;
    ref.listen(sharedExpensesControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });
    final provisions = ref.watch(provisionsProvider).value ?? const [];
    final linkedId = ref.watch(provisionLinksProvider).value?[transaction.id];
    final linked = provisions.where((p) => p.id == linkedId).firstOrNull;
    final linking = ref.watch(provisionsControllerProvider).isLoading;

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
            if (transaction.isShared) ...[
              if (!othersExpense &&
                  personalAmount != null &&
                  !personalAmount.isZero)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CategoryAvatar(
                    category: categories[personalSplit?.categoryId],
                  ),
                  title: Text(
                    l10n.sharedExpensePersonalPart(
                      l10n.formatMoney(personalAmount),
                    ),
                  ),
                  subtitle: Text(
                    categories[personalSplit?.categoryId] == null
                        ? ''
                        : categoryName(
                            l10n,
                            categories[personalSplit?.categoryId]!,
                          ),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  enabled: !busy,
                  onTap: () => _changeCategory(context, ref, transaction),
                ),
              SharedExpenseSection(transaction: transaction),
            ] else if (transaction.isSplit)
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
            if (!othersExpense &&
                !transaction.isTransfer &&
                (provisions.isNotEmpty || linkedId != null))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(l10n.transactionProvision),
                subtitle: Text(linked?.name ?? l10n.transactionNoProvision),
                trailing: const Icon(Icons.edit_outlined),
                enabled: !linking,
                onTap: () => _changeProvision(context, ref, linkedId),
              ),
            if (account != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(l10n.transactionAccount),
                subtitle: Text(account.name),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notes),
              title: Text(l10n.transactionBankLabel),
              subtitle: SelectableText(transaction.rawLabel),
            ),
            if (!transaction.isShared) ...[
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
            if (shareable) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => shareExpense(context, ref, transaction),
                icon: const Icon(Icons.group_add_outlined),
                label: Text(l10n.sharedExpenseAction),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
