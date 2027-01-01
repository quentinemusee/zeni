import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/late_changes/presentation/figures_without.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/presentation/settle_debt.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Who owes whom in the current shared space, and why: the shared expenses
/// and the payments that settled them.
class BalancePage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final space = ref.watch(currentSpaceProvider).value;
    if (space != null && space.isPersonal) return const NoGroupPage();
    if (space == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: WaitingForSync()),
      );
    }
    final debts = ref.watch(settlePlanProvider(space.id)).value ?? const [];
    final balances =
        ref.watch(memberBalancesProvider(space.id)).value ?? const [];
    final settlements =
        ref.watch(settlementsProvider(space.id)).value ?? const [];
    final transactions = [
      for (final t
          in ref.watch(transactionsProvider).value ??
              const <AccountTransaction>[])
        if (t.sharedSpaceId == space.id) t,
    ];

    return Scaffold(
      appBar: AppBar(title: Text(l10n.balanceTitle)),
      body: RefreshPlaceholders(
        onRefresh: ref.read(sharingControllerProvider.notifier).refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            16,
            8,
            16,
            32,
          ).aboveNavigationBar(context),
          children: [
            _DebtsCard(debts: debts, spaceId: space.id),
            // With two members, the debt already says it all.
            if (debts.isNotEmpty && balances.length > 2) ...[
              SectionHeader(title: l10n.balanceMembers),
              Card(
                child: Column(
                  children: [
                    for (final balance in balances)
                      _BalanceTile(balance: balance),
                  ],
                ),
              ),
            ],
            SectionHeader(title: l10n.balanceExpenses),
            Card(
              child: Column(
                children: [
                  if (transactions.isEmpty)
                    ListTile(title: Text(l10n.balanceNoExpenses)),
                  for (final transaction in transactions)
                    _ExpenseTile(transaction: transaction),
                ],
              ),
            ),
            if (settlements.isNotEmpty) ...[
              SectionHeader(title: l10n.balanceSettlements),
              Card(
                child: Column(
                  children: [
                    for (final settlement in settlements)
                      _SettlementTile(settlement: settlement),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The payments that settle everything, those of the user as buttons.
class _DebtsCard extends ConsumerWidget {
  const new({required this.debts, required this.spaceId});

  final String spaceId;

  final List<SettleTransfer> debts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (debts.isEmpty)
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: context.zeniColors.jade,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.balanceSettled,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
            for (final debt in debts) ...[
              Text(
                debtText(context, ref, debt),
                style: theme.textTheme.titleLarge,
              ),
              _PaymentHint(debt: debt),
              const SizedBox(height: 12),
              SettleButton(debt: debt, filled: true),
              const SizedBox(height: 16),
            ],
            if (debts.isEmpty) const SizedBox(height: 8),
            FiguresWithout(spaceId: spaceId),
            Text(
              l10n.balanceHelp,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user that one of their transfers may have paid [debt]: they
/// alone know, since the group may not see the account it is on.
class _PaymentHint extends ConsumerWidget {
  const new({required this.debt});

  final SettleTransfer debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments =
        ref.watch(debtPaymentsProvider(debt.spaceId)).value ?? const [];
    final payment = payments
        .where(
          (payment) =>
              payment.fromUser == debt.fromUser &&
              payment.toUser == debt.toUser &&
              payment.currency == debt.amount.currency,
        )
        .firstOrNull;
    if (payment == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        context.l10n.balanceMaybePaid(
          paymentSide(ref, from: debt.fromUser, to: debt.toUser),
          context.l10n.formatShortDate(payment.on),
        ),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// What a member is owed or owes, in all.
class _BalanceTile extends ConsumerWidget {
  const new({required this.balance});

  final MemberBalance balance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = memberName(ref, context.l10n, balance.spaceId, balance.userId);
    final colors = context.zeniColors;
    return ListTile(
      leading: MemberAvatar(name: name),
      title: Text(name),
      trailing: Text(
        context.money(balance.net, signed: true),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: balance.net.isZero
              ? null
              : balance.net.isNegative
              ? colors.vermilion
              : colors.income,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// An expense shared with the group: who paid it, and the user's part.
class _ExpenseTile extends ConsumerWidget {
  const new({required this.transaction});

  final AccountTransaction transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final me = ref.watch(authUserIdProvider);
    final spaceId = transaction.sharedSpaceId!;
    final expense = ref.watch(
      sharedExpensesByIdProvider.select((byId) => byId[transaction.id]),
    );
    final part = expense?.shares.where((s) => s.userId == me).firstOrNull;
    final payer = transaction.paidBy;
    return ListTile(
      leading: CategoryAvatar(category: groupCategory(ref, transaction)),
      title: Text(
        transaction.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          [
            l10n.formatShortDate(transaction.bookedAt),
            if (payer != null)
              l10n.sharedExpensePaidBy(
                payer == me ? 'from' : 'other',
                memberName(ref, l10n, spaceId, payer),
              ),
          ].join(' · '),
          if (part != null && (expense?.balanced ?? false))
            l10n.balanceYourPart(context.money(_positive(part.amount))),
        ].join('\n'),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WaitingMark(
            transaction.id,
            padding: const EdgeInsetsDirectional.only(end: 6),
          ),
          Text(
            context.money(expense?.amount ?? transaction.amount, signed: true),
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      onTap: () =>
          unawaited(showTransactionSheet(context, ref, transaction.id)),
    );
  }

  static Money _positive(Money amount) => amount.isNegative ? -amount : amount;
}

/// A payment that settled debts, with a way to undo it.
class _SettlementTile extends ConsumerWidget {
  const new({required this.settlement});

  final Settlement settlement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final busy = ref.watch(sharedExpensesControllerProvider).isLoading;
    // Noted on this phone, and not on the server yet.
    final waiting = ref
        .watch(waitingListProvider)
        .where((change) => change.id == settlement.id)
        .firstOrNull;
    final Settlement(:spaceId, :fromUser, :toUser, :amount) = settlement;
    return ListTile(
      leading: Icon(Icons.handshake_outlined, color: context.zeniColors.jade),
      title: Text(
        l10n.balancePaid(
          paymentSide(ref, from: fromUser, to: toUser),
          memberName(ref, l10n, spaceId, fromUser),
          context.money(amount),
          memberName(ref, l10n, spaceId, toUser),
        ),
      ),
      subtitle: Text(
        [
          l10n.formatShortDate(settlement.createdAt),
          if (settlement.transactionId != null) l10n.balanceFromTransfer,
          if (waiting != null) l10n.waitingMark,
        ].join(' · '),
      ),
      trailing: waiting != null
          ? waiting.left
                ? null
                : TextButton(
                    onPressed: () => unawaited(
                      ref.read(lateChangesProvider.notifier).undo(waiting.id),
                    ),
                    child: Text(l10n.undo),
                  )
          : IconButton(
              tooltip: l10n.delete,
              icon: const Icon(Icons.delete_outline),
              onPressed: busy
                  ? null
                  : () async {
                      final controller = ref.read(
                        sharedExpensesControllerProvider.notifier,
                      );
                      if (await confirmDelete(
                        context,
                        l10n.balanceDeleteSettlement,
                      )) {
                        await controller.deleteSettlement(settlement.id);
                      }
                    },
            ),
    );
  }
}
