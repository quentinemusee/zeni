import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_controller.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/contributions/presentation/sender_question.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// Who sent a transfer to the joint account, among the details of the
/// transaction: it can be corrected there. Nothing for any other transaction.
class ContributionRow extends ConsumerWidget {
  /// Creates the row.
  const new({required this.transaction, required this.account, super.key});

  /// The transaction.
  final AccountTransaction transaction;

  /// Its account.
  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contributions = ref.watch(shownContributionsProvider);
    if (contributions == null ||
        transaction.isPending ||
        transaction.isTransfer ||
        transaction.amount.cents <= 0 ||
        !ref
            .watch(jointAccountsProvider)
            .any((joint) => joint.id == account.id)) {
      return const SizedBox.shrink();
    }
    final known = contributions.transfers[transaction.id];
    // Without a plan, nobody asks where the money comes from.
    if (known == null && contributions.latestPlan == null) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return ListTile(
      leading: const SizedBox.square(
        dimension: 40,
        child: Icon(contributionIcon),
      ),
      title: Text(l10n.contributionRow),
      subtitle: Text(switch (known?.origin) {
        null || TransferOrigin.elsewhere => l10n.contributionNot,
        TransferOrigin.unknown => l10n.contributionWho,
        TransferOrigin.member => _sender(context, ref, known!),
        TransferOrigin.uncounted => l10n.contributionRowUncounted(
          contributorName(ref, l10n, account.spaceId, known!.userId),
        ),
      }),
      trailing: const Icon(Icons.edit_outlined),
      enabled: !ref.watch(contributionsControllerProvider).isLoading,
      onTap: () => unawaited(
        chooseSender(
          context,
          ref,
          spaceId: account.spaceId,
          transaction: transaction,
          known: known,
        ),
      ),
    );
  }

  /// Who sent [transfer] and for which month, or on top of what was asked.
  String _sender(
    BuildContext context,
    WidgetRef ref,
    ContributionTransfer transfer,
  ) {
    final l10n = context.l10n;
    final name = contributorName(ref, l10n, account.spaceId, transfer.userId);
    final month = transfer.month;
    return month == null || transfer.isExtra
        ? l10n.contributionRowExtra(name)
        : l10n.contributionRowFor(
            name,
            contributionMonthName(context, ref, month),
          );
  }
}
