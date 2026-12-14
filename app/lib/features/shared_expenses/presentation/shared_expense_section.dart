import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/shared_expenses/presentation/shares_sheet.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The name of [userId] among the members of [spaceId], "You" for the user.
String memberName(
  WidgetRef ref,
  AppLocalizations l10n,
  String spaceId,
  String userId,
) {
  if (userId == ref.watch(authUserIdProvider).value) return l10n.you;
  final members = ref.watch(spaceMembersProvider(spaceId)).value ?? const [];
  return members.where((m) => m.userId == userId).firstOrNull?.displayName ??
      l10n.requestFormerMember;
}

/// Asks the user to confirm [message] with the [action] button.
Future<bool> confirmAction(
  BuildContext context,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Shares [transaction] with a group the user picks.
Future<void> shareExpense(
  BuildContext context,
  WidgetRef ref,
  AccountTransaction transaction,
) async {
  final l10n = context.l10n;
  final spaces = spacesToShareWith(ref.read(spacesProvider).value ?? const []);
  if (spaces.isEmpty) {
    showMessage(context, l10n.sharedExpenseNoSpace);
    return;
  }
  final space = spaces.length == 1
      ? spaces.single
      : await showDialog<Space>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: Text(l10n.sharedExpensePickSpace),
            children: [
              for (final space in spaces)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(space),
                  child: Text(spaceLabel(l10n, space)),
                ),
            ],
          ),
        );
  if (space == null) return;
  // Its members, for free shares.
  unawaited(ref.read(sharingRepositoryProvider).refresh(space.id));
  if (!context.mounted) return;
  final draft = await showSharesSheet(
    context,
    spaceId: space.id,
    total: transaction.amount,
    visibleTo: spaceLabel(l10n, space),
  );
  if (draft == null) return;
  final shared = await ref
      .read(sharedExpensesControllerProvider.notifier)
      .share(
        transactionId: transaction.id,
        spaceId: space.id,
        amount: draft.amount == transaction.amount ? null : draft.amount,
        shares: draft.shares,
      );
  if (shared && context.mounted) showMessage(context, l10n.sharedExpenseSaved);
}

/// The shared part of a transaction: its group, who paid, its category in
/// the group and how it is divided.
class SharedExpenseSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const new({required this.transaction, super.key});

  /// A shared expense.
  final AccountTransaction transaction;

  @override
  ConsumerState<SharedExpenseSection> createState() =>
      _SharedExpenseSectionState();
}

class _SharedExpenseSectionState extends ConsumerState<SharedExpenseSection> {
  String get _spaceId => widget.transaction.sharedSpaceId!;

  @override
  void initState() {
    super.initState();
    // The names of the members, when the group was not opened yet.
    if (ref.read(spaceMembersProvider(_spaceId)).value?.isEmpty ?? true) {
      unawaited(ref.read(sharingRepositoryProvider).refresh(_spaceId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final transaction = widget.transaction;
    final me = ref.watch(authUserIdProvider).value;
    final expense = ref.watch(sharedExpensesByIdProvider)[transaction.id];
    final space = (ref.watch(spacesProvider).value ?? const [])
        .where((s) => s.id == _spaceId)
        .firstOrNull;
    final categories = ref.watch(categoriesByIdProvider);
    final splits =
        ref.watch(transactionSplitsProvider(transaction.id)).value ?? const [];
    final categoryId =
        splits
            .where((s) => categories[s.categoryId]?.spaceId == _spaceId)
            .firstOrNull
            ?.categoryId ??
        (transaction.spaceId == _spaceId ? transaction.categoryId : null);
    final category = categories[categoryId];
    final busy = ref.watch(sharedExpensesControllerProvider).isLoading;
    final controller = ref.read(sharedExpensesControllerProvider.notifier);
    final payer = transaction.paidBy;
    final mine = payer != null && payer == me;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: Text(
                l10n.sharedExpenseTitle(
                  space == null ? '' : spaceLabel(l10n, space),
                ),
              ),
              subtitle: Text(
                [
                  if (payer != null)
                    l10n.sharedExpensePaidBy(
                      memberName(ref, l10n, _spaceId, payer),
                    ),
                  if (expense != null) l10n.formatMoney(expense.amount),
                ].join(' · '),
              ),
            ),
            ListTile(
              leading: CategoryAvatar(category: category),
              title: Text(l10n.sharedExpenseCategory),
              subtitle: Text(
                category == null ? '' : categoryName(l10n, category),
              ),
              trailing: const Icon(Icons.edit_outlined),
              enabled: !busy,
              onTap: () async {
                final picked = await pickCategory(
                  context,
                  _spaceId,
                  selectedId: categoryId,
                );
                if (picked == null || picked == categoryId) return;
                await controller.setCategory(transaction.id, picked);
              },
            ),
            if (expense != null && !expense.balanced)
              ListTile(dense: true, title: Text(l10n.sharedExpenseNoDebt)),
            if (expense != null && expense.balanced)
              for (final share in expense.shares)
                ListTile(
                  dense: true,
                  title: Text(memberName(ref, l10n, _spaceId, share.userId)),
                  trailing: Text(l10n.formatMoney(share.amount)),
                ),
            if (mine && expense != null)
              OverflowBar(
                alignment: MainAxisAlignment.end,
                children: [
                  if (expense.balanced)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final draft = await showSharesSheet(
                                context,
                                spaceId: _spaceId,
                                total: expense.amount,
                                shares: expense.shares,
                              );
                              if (draft == null) return;
                              await controller.setShares(
                                transaction.id,
                                draft.shares,
                              );
                            },
                      child: Text(l10n.sharedExpenseEditShares),
                    ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirmAction(
                              context,
                              l10n.sharedExpenseUnshareConfirm,
                              l10n.sharedExpenseUnshare,
                            )) {
                              await controller.unshare(transaction.id);
                            }
                          },
                    child: Text(l10n.sharedExpenseUnshare),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
