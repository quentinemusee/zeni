import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/money_flow.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';

/// What a member was asked and paid in a month; it opens their transfers.
class ContributionPartTile extends ConsumerWidget {
  /// Creates the tile.
  const new({
    required this.spaceId,
    required this.contributions,
    required this.part,
    super.key,
  });

  /// The group.
  final String spaceId;

  /// The contributions of the group.
  final Contributions contributions;

  /// The part of the member.
  final MemberContribution part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.zeniColors;
    final member = (ref.watch(spaceMembersProvider(spaceId)).value ?? const [])
        .where((member) => member.userId == part.userId)
        .firstOrNull;
    final name = member?.displayName ?? l10n.requestFormerMember;
    final known = ref.watch(contributionTransactionsProvider);
    // What came in another currency pays nothing here, but it came.
    final uncounted = [
      for (final id in contributions.transfersOf(part, counted: false))
        ?known[id],
    ];
    final transfers = [
      for (final id in contributions.transfersOf(part)) ?known[id],
      ...uncounted,
    ]..sort((a, b) => b.bookedAt.compareTo(a.bookedAt));
    final paid = part.received + part.extra;
    final status = [
      contributionStatus(context, part),
      if (uncounted.isNotEmpty)
        l10n.contributionUncounted(
          MoneyFlow.each(
            uncounted,
            main: paid.currency,
            transfers: true,
          ).map((flow) => context.money(flow.incoming)).join(', '),
        ),
    ].where((text) => text.isNotEmpty).join(' · ');
    return ActionTile(
      leading: member == null
          ? MemberAvatar(name: name)
          : MemberAvatar.of(member),
      title: Text(
        member != null && member.userId == ref.watch(authUserIdProvider)
            ? l10n.spaceYou(name)
            : name,
      ),
      subtitle: status.isEmpty
          ? null
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                if (part.arrivedOn != null)
                  Icon(Icons.check_circle_outline, size: 18, color: colors.jade)
                else if (part.isLate)
                  Icon(Icons.schedule, size: 18, color: colors.amber),
                Expanded(child: Text(status)),
              ],
            ),
      // Nothing asked and nothing counted: the text tells what came.
      trailing: part.expected == null && paid.isZero
          ? null
          : Text(
              context.money(part.expected ?? paid),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      onTap: transfers.isEmpty
          ? null
          : () => unawaited(_openTransfers(context, ref, transfers)),
    );
  }

  /// Opens the only one of [transfers], or lets the user choose.
  static Future<void> _openTransfers(
    BuildContext context,
    WidgetRef ref,
    List<AccountTransaction> transfers,
  ) async {
    final id = transfers.length == 1
        ? transfers.single.id
        : await showSheet<String>(
            context,
            builder: (context) => ListView(
              shrinkWrap: true,
              children: [
                for (final transfer in transfers)
                  ListTile(
                    title: Text(transfer.title),
                    subtitle: Text(
                      context.l10n.formatShortDate(transfer.bookedAt),
                    ),
                    trailing: Text(
                      context.money(transfer.amount, signed: true),
                    ),
                    onTap: () => Navigator.of(context).pop(transfer.id),
                  ),
              ],
            ),
          );
    if (id != null && context.mounted) {
      await showTransactionSheet(context, ref, id);
    }
  }
}
