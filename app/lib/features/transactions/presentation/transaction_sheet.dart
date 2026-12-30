import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/contributions/presentation/contribution_row.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/change_category.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Shows the detail of a transaction.
Future<void> showTransactionSheet(
  BuildContext context,
  WidgetRef ref,
  String transactionId,
) async {
  final action = await showSheet<PageAction>(
    context,
    builder: (_) => TransactionSheet(transactionId: transactionId),
  );
  if (action != null && context.mounted) await action(context, ref);
}

/// The detail of a transaction: its category, which can change, its parts
/// and its shared part, where it was paid from, and the previous times.
class TransactionSheet extends ConsumerWidget {
  /// Creates the sheet.
  const new({required this.transactionId, super.key});

  /// The transaction shown.
  final String transactionId;

  Future<void> _changeProvision(
    BuildContext context,
    WidgetRef ref,
    String? linkedId,
  ) async {
    if (ReadOnly.refuses(context)) return;
    final l10n = context.l10n;
    final provisions = ref.read(provisionsProvider).value ?? const [];
    final picked = await showSheet<({String? id})>(
      context,
      builder: (context) => ListView(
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
              trailing: Text(context.money(provision.amount)),
              onTap: () => Navigator.of(context).pop((id: provision.id)),
            ),
        ],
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
    final account = ref.watch(accountsByIdProvider)[transaction.accountId];
    // Its page exists only when the space shows the account.
    final accountShown =
        ref.watch(shownAccountProvider(transaction.accountId)) != null;
    final splits = transaction.isSplit || transaction.isShared
        ? ref.watch(transactionSplitsProvider(transaction.id)).value ?? []
        : const <TransactionSplit>[];
    final me = ref.watch(authUserIdProvider);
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
    final provisions = ref.watch(provisionsProvider).value ?? const [];
    final linkedId = ref.watch(provisionLinksProvider).value?[transaction.id];
    final linked = provisions.where((p) => p.id == linkedId).firstOrNull;
    final linking = ref.watch(provisionsControllerProvider).isLoading;
    final previous = ref.watch(previousTransactionsProvider(transaction.id));
    final toSort = ref.watch(isToSortProvider)(transaction);
    void edit() => unawaited(changeCategory(context, ref, transaction));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            transaction.title,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            context.money(transaction.amount, signed: true),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: transaction.amount.isNegative || transaction.isTransfer
                  ? null
                  : context.zeniColors.income,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            [
              l10n
                  .formatDay(transaction.bookedAt, ref.watch(clockProvider))
                  .capitalized,
              if (transaction.isPending) l10n.transactionPending,
            ].join(' · '),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          _NotSaved(transactionId: transaction.id),
          const SizedBox(height: 16),
          if (transaction.isTransfer)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                l10n.transactionTransferNote,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          if (transaction.isShared) ...[
            SharedExpenseSection(transaction: transaction),
            const SizedBox(height: 12),
          ],
          Card(
            child: Column(
              children: [
                if (transaction.isShared) ...[
                  if (!othersExpense &&
                      personalAmount != null &&
                      !personalAmount.isZero)
                    ListTile(
                      leading: CategoryAvatar(
                        category: categories[personalSplit?.categoryId],
                      ),
                      title: Text(
                        l10n.sharedExpensePersonalPart(
                          context.money(personalAmount),
                        ),
                      ),
                      subtitle: switch (categories[personalSplit?.categoryId]) {
                        null => null,
                        final category => Text(categoryName(l10n, category)),
                      },
                      trailing: const Icon(Icons.edit_outlined),
                      enabled: !busy,
                      onTap: edit,
                    ),
                ] else if (transaction.isSplit)
                  for (final split in splits)
                    ListTile(
                      leading: CategoryAvatar(
                        category: categories[split.categoryId],
                      ),
                      title: Text(
                        categories[split.categoryId] == null
                            ? ''
                            : categoryName(l10n, categories[split.categoryId]!),
                      ),
                      trailing: Text(context.money(split.amount)),
                    )
                else
                  ListTile(
                    leading: CategoryAvatar(category: category),
                    title: Text(l10n.transactionCategory),
                    subtitle: category == null
                        ? null
                        : Text(
                            toSort
                                ? l10n.transactionsToSortFilter
                                : categoryName(l10n, category),
                          ),
                    trailing: const Icon(Icons.edit_outlined),
                    enabled: !busy,
                    onTap: edit,
                  ),
                if (!othersExpense &&
                    !transaction.isTransfer &&
                    (provisions.isNotEmpty || linkedId != null))
                  ListTile(
                    leading: const _RowIcon(Icons.event_repeat_outlined),
                    title: Text(l10n.transactionProvision),
                    subtitle: Text(linked?.name ?? l10n.transactionNoProvision),
                    trailing: const Icon(Icons.edit_outlined),
                    enabled: !linking,
                    onTap: () => _changeProvision(context, ref, linkedId),
                  ),
                if (account != null)
                  ContributionRow(transaction: transaction, account: account),
                if (account != null)
                  ListTile(
                    leading: _RowIcon(
                      account.isCard ? Icons.credit_card : account.kind.icon,
                    ),
                    title: Text(l10n.transactionAccount),
                    subtitle: Text(
                      [account.name, ?account.institutionName].join(' · '),
                    ),
                    trailing: accountShown
                        ? const Icon(Icons.chevron_right)
                        : null,
                    onTap: accountShown
                        ? () {
                            Navigator.of(context).pop();
                            unawaited(openAccount(context, account.id));
                          }
                        : null,
                  ),
                ListTile(
                  leading: const _RowIcon(Icons.notes),
                  title: Text(l10n.transactionBankLabel),
                  subtitle: SelectableText(transaction.rawLabel),
                ),
              ],
            ),
          ),
          if (previous.isNotEmpty) ...[
            SectionHeader(
              title: l10n.transactionPrevious,
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 4),
            ),
            for (final other in previous.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n
                            .formatDay(other.bookedAt, ref.watch(clockProvider))
                            .capitalized,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Text(
                      context.money(other.amount, signed: true),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 16),
          if (previous.isNotEmpty)
            FilledButton.tonalIcon(
              onPressed: () {
                ref
                    .read(transactionFilterStateProvider.notifier)
                    .searchTitle(transaction.title);
                Navigator.of(context).pop();
                const TransactionsRoute().go(context);
              },
              icon: const Icon(Icons.search),
              label: Text(l10n.transactionAllFrom(transaction.title)),
            ),
          if (!transaction.isShared) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      // The parts of a shared expense need the server.
                      final keeps = transaction.isShared ? null : 'split';
                      if (ReadOnly.refuses(context, keeps: keeps)) return;
                      Navigator.of(context).pop();
                      unawaited(
                        openForm(
                          context,
                          SplitRoute(transactionId: transaction.id),
                          keeps: keeps,
                        ),
                      );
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
    );
  }
}

/// An icon as wide as a [CategoryAvatar], to line the rows up.
class _RowIcon extends StatelessWidget {
  const new(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: 40, child: Icon(icon));
}

/// Tells that the transaction shows a change the phone keeps, with the way
/// to take it back as long as it never left.
class _NotSaved extends ConsumerWidget {
  const new({required this.transactionId});

  final String transactionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(waitingTargetsProvider).contains(transactionId)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    // Its own change: one that only follows another is taken back there.
    final change = ref
        .watch(waitingListProvider)
        .where((change) => change.target == transactionId && !change.left)
        .lastOrNull;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(waitingIcon, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            l10n.waitingMark,
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          ),
        ),
        if (change != null)
          TextButton(
            onPressed: () => unawaited(
              ref.read(lateChangesProvider.notifier).undo(change.id),
            ),
            child: Text(l10n.undo),
          ),
      ],
    );
  }
}
