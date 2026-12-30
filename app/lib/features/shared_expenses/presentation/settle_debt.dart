import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';

/// Which member of a payment the user is, as the texts about it expect:
/// `from`, `to` or `other`. For the `build` of a widget.
String paymentSide(WidgetRef ref, {required String from, String? to}) {
  final me = ref.watch(authUserIdProvider);
  if (me == null) return 'other';
  if (me == from) return 'from';
  return me == to ? 'to' : 'other';
}

/// Who owes what to whom, from the side of the user. For the `build` of a
/// widget.
String debtText(BuildContext context, WidgetRef ref, SettleTransfer debt) {
  final l10n = context.l10n;
  return l10n.balanceOwes(
    paymentSide(ref, from: debt.fromUser, to: debt.toUser),
    memberName(ref, l10n, debt.spaceId, debt.fromUser),
    context.money(debt.amount),
    memberName(ref, l10n, debt.spaceId, debt.toUser),
  );
}

/// Records that a debt was paid, once the user confirms it. While the phone
/// keeps a repayment of it, tells so instead: the debt still shows, only the
/// server works it out, and a second repayment would count twice.
class SettleButton extends ConsumerWidget {
  /// Creates the button that settles [debt].
  const new({required this.debt, this.filled = false, super.key});

  /// The debt.
  final SettleTransfer debt;

  /// Whether it is the main action of its page.
  final bool filled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final SettleTransfer(:spaceId, :fromUser, :toUser, :amount) = debt;
    final target = SettleChange.debt(
      spaceId,
      fromUser,
      toUser,
      amount.currency,
    );
    if (ref.watch(waitingTargetsProvider).contains(target)) {
      return filled
          ? NotSavedMark(target: target)
          : WaitingMark(target, padding: const EdgeInsets.all(12));
    }
    final fromName = memberName(ref, l10n, spaceId, fromUser);
    final toName = memberName(ref, l10n, spaceId, toUser);
    final busy = ref.watch(sharedExpensesControllerProvider).isLoading;
    final question = l10n.balanceSettleConfirm(
      paymentSide(ref, from: fromUser, to: toUser),
      fromName,
      l10n.formatMoney(amount),
      toName,
    );
    Future<void> settle() async {
      // The button leaves with the debt.
      final messenger = ScaffoldMessenger.of(context);
      final controller = ref.read(sharedExpensesControllerProvider.notifier);
      final changes = ref.read(lateChangesProvider.notifier);
      if (await confirmAction(
        context,
        question,
        l10n.balanceSettle,
        keeps: 'settle',
      )) {
        final made = await controller.settle(
          debt,
          fromName: fromName,
          toName: toName,
        );
        if (made != null) tellKept(messenger, l10n, changes, made);
      }
    }

    final onPressed = busy ? null : () => unawaited(settle());
    final label = Text(l10n.balanceSettle);
    return filled
        ? FilledButton(onPressed: onPressed, child: label)
        : TextButton(onPressed: onPressed, child: label);
  }
}
