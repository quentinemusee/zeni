import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/shared_expenses/presentation/settle_debt.dart';

/// Lists the changes kept on the phone, each with the way to take it back as
/// long as it never left.
Future<void> showWaitingChanges(BuildContext context) =>
    showSheet<void>(context, builder: (_) => const _WaitingChanges());

/// The repayment [change] notes, from the side of the user. For the `build`
/// of a widget.
String settleText(BuildContext context, WidgetRef ref, SettleChange change) =>
    context.l10n.balancePaid(
      paymentSide(ref, from: change.fromUser, to: change.toUser),
      change.fromName,
      context.money(change.amount),
      change.toName,
    );

class _WaitingChanges extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final changes = ref.watch(waitingListProvider);
    String line(Change change) => switch (change) {
      SortChange(:final label, :final amount, :final categoryName) =>
        l10n.waitingSort(label, context.money(amount), categoryName),
      SplitChange(:final label, :final amount, :final parts) =>
        l10n.waitingSplit(label, context.money(amount), parts.length),
      BalanceChange(:final name, :final balance) => l10n.waitingBalance(
        name,
        context.money(balance),
      ),
      ShareChange(
        :final label,
        :final wanted,
        :final seen,
        :final currency,
        :final spaceName,
      ) =>
        l10n.waitingShare(
          !wanted.isShared
              ? 'none'
              : change.keepsParts
              ? 'shares'
              : 'shared',
          label,
          context.money(Money(wanted.cents ?? seen?.cents ?? 0, currency)),
          spaceName,
        ),
      final SettleChange change => settleText(context, ref, change),
      ReadChange() || LostChanges() => '',
    };
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            l10n.waitingTitle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final waiting in changes)
          ListTile(
            leading: Icon(waitingIcon, semanticLabel: l10n.waitingMark),
            title: Text(line(waiting.change)),
            trailing: waiting.left
                ? null
                : TextButton(
                    onPressed: () => unawaited(
                      ref.read(lateChangesProvider.notifier).undo(waiting.id),
                    ),
                    child: Text(l10n.undo),
                  ),
          ),
      ],
    );
  }
}
