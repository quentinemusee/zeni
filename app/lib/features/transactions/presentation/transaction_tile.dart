import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/change_category.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// One transaction of a list. A tap opens its detail; a tap on its category
/// changes it at once.
class TransactionTile extends ConsumerWidget {
  /// Creates the tile.
  const new({
    required this.transaction,
    this.showAccount = true,
    this.showDate = false,
    this.part,
    super.key,
  });

  /// The transaction.
  final AccountTransaction transaction;

  /// Whether to name the account, when the list mixes several ones.
  final bool showAccount;

  /// Whether to tell the date, when the list has no day headers.
  final bool showDate;

  /// The part of the amount that counts in the list, when it is not all of
  /// it.
  final Money? part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final category = ref.watch(
      categoriesByIdProvider.select((map) => map[transaction.categoryId]),
    );
    final account = showAccount
        ? ref.watch(
            accountsByIdProvider.select((map) => map[transaction.accountId]),
          )
        : null;
    final toSort = ref.watch(isToSortProvider)(transaction);
    // The parts of a split or shared one are sorted from its detail.
    final sortable = !transaction.isSplit && !transaction.isShared;

    final what = transaction.isSplit
        ? l10n.transactionSplitBadge
        : toSort
        ? l10n.transactionsToSortFilter
        : category == null
        ? null
        : categoryName(l10n, category);
    final details = [
      if (showDate) l10n.formatShortDate(transaction.bookedAt),
      ?account?.shownName,
      if (transaction.isShared) l10n.accountShared,
      if (transaction.isPending) l10n.transactionPending,
    ].join(' · ');
    void open() =>
        unawaited(showTransactionSheet(context, ref, transaction.id));
    void sort() => unawaited(changeCategory(context, ref, transaction));

    final tile = ListTile(
      contentPadding: const EdgeInsets.only(left: 12, right: 16),
      horizontalTitleGap: 8,
      minVerticalPadding: 10,
      shape: const RoundedRectangleBorder(),
      leading: ExcludeSemantics(
        child: Tooltip(
          message: sortable
              ? l10n.transactionChangeCategory
              : l10n.transactionCategory,
          child: InkResponse(
            radius: 28,
            onTap: sortable ? sort : open,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: CategoryAvatar(
                  category: transaction.isSplit ? null : category,
                ),
              ),
            ),
          ),
        ),
      ),
      title: Text(
        transaction.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (what != null)
              TextSpan(
                text: what,
                style: toSort
                    ? TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      )
                    : null,
              ),
            if (what != null && details.isNotEmpty) const TextSpan(text: ' · '),
            TextSpan(text: details),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WaitingMark(
            transaction.id,
            padding: const EdgeInsetsDirectional.only(end: 6),
          ),
          Text(
            context.money(part ?? transaction.amount, signed: true),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: transaction.isPending || transaction.isTransfer
                  ? scheme.onSurfaceVariant
                  : transaction.amount.isNegative
                  ? scheme.onSurface
                  : context.zeniColors.income,
            ),
          ),
        ],
      ),
      onTap: open,
    );
    // A single stop for a screen reader, which offers the category among the
    // actions of the line.
    return MergeSemantics(
      child: Semantics(
        customSemanticsActions: {
          if (sortable)
            CustomSemanticsAction(label: l10n.transactionChangeCategory): sort,
        },
        child: tile,
      ),
    );
  }
}
