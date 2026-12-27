import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/presentation/contributions_controller.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';

/// Asks who sent a transfer to the joint account that several members may
/// have: one touch answers.
class SenderQuestion extends ConsumerWidget {
  /// Creates the card.
  const new({
    required this.spaceId,
    required this.transfer,
    required this.others,
    super.key,
  });

  /// The group.
  final String spaceId;

  /// The transfer.
  final AccountTransaction transfer;

  /// How many more there are to ask about.
  final int others;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final me = ref.watch(authUserIdProvider);
    final busy = ref.watch(contributionsControllerProvider).isLoading;

    Future<void> answer(String? userId) async {
      if (ReadOnly.refuses(context)) return;
      await ref
          .read(contributionsControllerProvider.notifier)
          .setSender(transfer.id, userId);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.contributionWho, style: theme.textTheme.titleLarge),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(transfer.title),
              subtitle: Text(
                [
                  l10n.contributionReceived(
                    context.money(transfer.amount),
                    l10n.formatShortDate(transfer.bookedAt),
                  ),
                  if (others > 0) l10n.contributionWhoMore(others),
                ].join(' '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  unawaited(showTransactionSheet(context, ref, transfer.id)),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final member in ref.watch(
                  contributingMembersProvider(spaceId),
                ))
                  FilledButton.tonal(
                    onPressed: busy
                        ? null
                        : () => unawaited(answer(member.userId)),
                    child: Text(
                      member.userId == me ? l10n.you : member.displayName,
                    ),
                  ),
                TextButton(
                  onPressed: busy ? null : () => unawaited(answer(null)),
                  child: Text(l10n.contributionNot),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the user say who sent [transaction], a transfer to the joint account
/// of [spaceId], or that it is not a contribution; [known] is what Zeni says
/// so far.
Future<void> chooseSender(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  required AccountTransaction transaction,
  required ContributionTransfer? known,
}) async {
  if (ReadOnly.refuses(context)) return;
  final l10n = context.l10n;
  final me = ref.read(authUserIdProvider);
  final members = ref.read(contributingMembersProvider(spaceId));
  final isElsewhere = known?.origin == TransferOrigin.elsewhere;
  final picked = await showSheet<({String? userId})>(
    context,
    builder: (context) => ListView(
      shrinkWrap: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            l10n.contributionWho,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final member in members)
          ListTile(
            leading: MemberAvatar.of(member),
            title: Text(
              member.userId == me
                  ? l10n.spaceYou(member.displayName)
                  : member.displayName,
            ),
            trailing: known?.userId == member.userId
                ? const Icon(Icons.check)
                : null,
            selected: known?.userId == member.userId,
            onTap: () => Navigator.of(context).pop((userId: member.userId)),
          ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.link_off)),
          title: Text(l10n.contributionNot),
          trailing: isElsewhere ? const Icon(Icons.check) : null,
          selected: isElsewhere,
          onTap: () => Navigator.of(context).pop((userId: null)),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  final isSame = picked.userId == null
      ? isElsewhere
      : picked.userId == known?.userId;
  if (isSame) return;
  await ref
      .read(contributionsControllerProvider.notifier)
      .setSender(transaction.id, picked.userId);
}
