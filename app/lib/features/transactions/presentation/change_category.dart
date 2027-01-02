import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Asks for the category of [transaction] and saves it, for its past twins
/// too when the user wants. Tells whether it was changed, or kept to be.
Future<bool> changeCategory(
  BuildContext context,
  WidgetRef ref,
  AccountTransaction transaction,
) async {
  // The personal part of a shared expense needs the server.
  if (ReadOnly.refuses(context, keeps: transaction.isShared ? null : 'sort')) {
    return false;
  }
  final l10n = context.l10n;
  // The row may leave the list (no longer to sort) before the end.
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(transactionsControllerProvider.notifier);
  final changes = ref.read(lateChangesProvider.notifier);
  final categoryId = await pickCategory(
    context,
    transaction.spaceId,
    selectedId: transaction.categoryId,
  );
  if (categoryId == null || !context.mounted) return false;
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
    if (answer == null) return false;
    applyToPast = answer;
  }
  final made = await controller.setCategory(
    transaction,
    categoryId,
    applyToPast: applyToPast,
  );
  if (made == null) return false;
  if (made.isKept && !made.isLeaving) {
    tellKept(messenger, l10n, changes, made);
  } else {
    showMessageOn(messenger, l10n.transactionCategorySaved);
  }
  return true;
}
