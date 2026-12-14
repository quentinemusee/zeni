import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Who owes whom in the current shared space: the payments that settle it,
/// each member's balance, the shared expenses and the settlements.
class BalancePage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final space = ref.watch(currentSpaceProvider).value;
    if (space == null || space.isPersonal) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    String name(String userId) => memberName(ref, l10n, space.id, userId);
    final plan = ref.watch(settlePlanProvider(space.id)).value ?? const [];
    final balances =
        ref.watch(memberBalancesProvider(space.id)).value ?? const [];
    final settlements =
        ref.watch(settlementsProvider(space.id)).value ?? const [];
    final expenses = ref.watch(sharedExpensesByIdProvider);
    final transactions = [
      for (final t
          in ref.watch(transactionsProvider).value ??
              const <AccountTransaction>[])
        if (t.sharedSpaceId == space.id) t,
    ];
    final busy = ref.watch(sharedExpensesControllerProvider).isLoading;
    final controller = ref.read(sharedExpensesControllerProvider.notifier);

    ref.listen(sharedExpensesControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.balanceTitle),
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: ref.read(sharingControllerProvider.notifier).refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(l10n.balanceHelp),
            ),
            if (plan.isEmpty)
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: Text(l10n.balanceSettled),
              ),
            for (final transfer in plan)
              ListTile(
                title: Text(
                  l10n.balanceOwes(
                    name(transfer.fromUser),
                    l10n.formatMoney(transfer.amount),
                    name(transfer.toUser),
                  ),
                ),
                trailing: FilledButton.tonal(
                  onPressed: busy
                      ? null
                      : () async {
                          if (await confirmAction(
                            context,
                            l10n.balanceSettleConfirm(
                              name(transfer.fromUser),
                              l10n.formatMoney(transfer.amount),
                              name(transfer.toUser),
                            ),
                            l10n.balanceSettle,
                          )) {
                            await controller.settle(transfer);
                          }
                        },
                  child: Text(l10n.balanceSettle),
                ),
              ),
            if (balances.isNotEmpty) ...[
              const Divider(),
              _Header(l10n.balanceMembers),
              for (final balance in balances)
                ListTile(
                  title: Text(name(balance.userId)),
                  trailing: Text(
                    l10n.formatMoney(balance.net),
                    style: TextStyle(
                      color: balance.net.isNegative
                          ? theme.colorScheme.error
                          : null,
                    ),
                  ),
                ),
            ],
            const Divider(),
            _Header(l10n.balanceExpenses),
            if (transactions.isEmpty)
              ListTile(title: Text(l10n.balanceNoExpenses)),
            for (final transaction in transactions)
              ListTile(
                title: Text(
                  transaction.rawLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    l10n.formatDate(transaction.bookedAt),
                    if (transaction.paidBy case final payer?)
                      l10n.sharedExpensePaidBy(name(payer)),
                  ].join(' · '),
                ),
                trailing: Text(
                  l10n.formatMoney(
                    expenses[transaction.id]?.amount ?? transaction.amount,
                  ),
                ),
                onTap: () => showTransactionSheet(context, transaction.id),
              ),
            if (settlements.isNotEmpty) ...[
              const Divider(),
              _Header(l10n.balanceSettlements),
              for (final settlement in settlements)
                ListTile(
                  title: Text(
                    l10n.balancePaid(
                      name(settlement.fromUser),
                      l10n.formatMoney(settlement.amount),
                      name(settlement.toUser),
                    ),
                  ),
                  subtitle: Text(
                    [
                      l10n.formatDate(settlement.createdAt),
                      if (settlement.transactionId != null)
                        l10n.balanceFromTransfer,
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: l10n.delete,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirmDelete(
                              context,
                              l10n.balanceDeleteSettlement,
                            )) {
                              await controller.deleteSettlement(settlement.id);
                            }
                          },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );
}
