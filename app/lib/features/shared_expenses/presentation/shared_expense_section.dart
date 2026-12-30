import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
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
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The name of [userId] among the members of [spaceId], "You" for the user.
String memberName(
  WidgetRef ref,
  AppLocalizations l10n,
  String spaceId,
  String userId,
) {
  if (userId == ref.watch(authUserIdProvider)) return l10n.you;
  final members = ref.watch(spaceMembersProvider(spaceId)).value ?? const [];
  return members.where((m) => m.userId == userId).firstOrNull?.displayName ??
      l10n.requestFormerMember;
}

/// The category of a shared [transaction] in its group; the user may see
/// another one in their own space. For the `build` of a widget.
Category? groupCategory(WidgetRef ref, AccountTransaction transaction) {
  final spaceId = transaction.sharedSpaceId;
  final categories = ref.watch(categoriesByIdProvider);
  final parts = ref.watch(transactionPartsProvider).value?[transaction.id];
  return categories[parts
          ?.where((part) => categories[part.categoryId]?.spaceId == spaceId)
          .firstOrNull
          ?.categoryId] ??
      (transaction.spaceId == spaceId
          ? categories[transaction.categoryId]
          : null);
}

/// Shares [transaction] with a group the user picks, from the sheet that
/// shows it: its shared part then shows there.
Future<void> shareExpense(
  BuildContext context,
  WidgetRef ref,
  AccountTransaction transaction,
) async {
  if (ReadOnly.refuses(context, keeps: 'share')) return;
  final l10n = context.l10n;
  // The sheet may be closed before the end.
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(sharedExpensesControllerProvider.notifier);
  final changes = ref.read(lateChangesProvider.notifier);
  final spaces = spacesToShareWith(ref.read(spacesProvider).value ?? const []);
  if (spaces.isEmpty) {
    final add = await confirmAction(
      context,
      l10n.sharedExpenseNoSpace,
      l10n.spaceAdd,
    );
    if (add && context.mounted) Navigator.of(context).pop<PageAction>(addSpace);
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
  final made = await controller.share(
    transaction,
    space: space,
    amount: draft.amount,
    shares: draft.shares,
  );
  if (made != null) tellKept(messenger, l10n, changes, made);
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
    final me = ref.watch(authUserIdProvider);
    final expense = ref.watch(sharedExpensesByIdProvider)[transaction.id];
    final space = (ref.watch(spacesProvider).value ?? const [])
        .where((s) => s.id == _spaceId)
        .firstOrNull;
    final category = groupCategory(ref, transaction);
    final busy = ref.watch(sharedExpensesControllerProvider).isLoading;
    final controller = ref.read(sharedExpensesControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final changes = ref.read(lateChangesProvider.notifier);
    void tell(Made? made) {
      if (made != null) tellKept(messenger, l10n, changes, made);
    }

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
                      mine ? 'from' : 'other',
                      memberName(ref, l10n, _spaceId, payer),
                    ),
                  if (expense != null) context.money(expense.amount),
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
                if (ReadOnly.refuses(context)) return;
                final picked = await pickCategory(
                  context,
                  _spaceId,
                  selectedId: category?.id,
                );
                if (picked == null || picked == category?.id) return;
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
                  trailing: Text(context.money(share.amount)),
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
                              if (ReadOnly.refuses(context, keeps: 'share')) {
                                return;
                              }
                              final draft = await showSharesSheet(
                                context,
                                spaceId: _spaceId,
                                total: expense.amount,
                                // None yet: shared without a connection,
                                // with the split of the group.
                                shares: expense.shares.isEmpty
                                    ? null
                                    : expense.shares,
                              );
                              if (draft == null) return;
                              tell(
                                await controller.setShares(
                                  transaction,
                                  expense,
                                  draft.shares,
                                  space: space,
                                ),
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
                              keeps: 'share',
                            )) {
                              tell(
                                await controller.unshare(
                                  transaction,
                                  space: space,
                                ),
                              );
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
