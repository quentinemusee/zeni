import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/closes_when_gone.dart';
import 'package:zeni/core/ui/month_bars.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/spending_month.dart';
import 'package:zeni/features/budgets/presentation/budget_spending.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_page.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/notifications/presentation/budget_alerts.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// What a budget is made of: how the month goes, the months before, and the
/// operations behind the figure.
class BudgetDetailPage extends ConsumerWidget {
  /// Creates the page of [budgetId].
  const new({required this.budgetId, super.key});

  /// The budget.
  final String budgetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final overview = ref.watch(budgetOverviewProvider).value;
    final progress = overview?.budgets
        .where((budget) => budget.budgetId == budgetId)
        .firstOrNull;
    // A budget that ended is still part of the months before.
    final current = ref.watch(currentBudgetOverviewProvider).value;
    final ongoing = current?.budgets
        .where((budget) => budget.budgetId == budgetId)
        .firstOrNull;
    // The name stays while another month loads.
    final subject = ref.watch(subjectOfBudgetProvider(budgetId));
    final categoryId = subject?.categoryId;
    final category = ref.watch(categoriesByIdProvider)[categoryId];
    final month = ref.watch(shownBudgetMonthProvider);
    final today = ref.watch(clockProvider);
    final months = subject == null
        ? const <SpendingMonth>[]
        : ref.watch(spendingMonthsProvider(categoryId));
    final shown = months.where((m) => m.month == month).firstOrNull;
    final operations = shown?.transactions ?? const <AccountTransaction>[];
    final spent = ref.watch(spentCentsProvider);
    final yearly = progress == null || shown == null
        ? 0
        : progress.spent.cents - shown.cents;

    return ClosesWhenGone(
      exists: current == null ? null : ongoing != null,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            subject == (categoryId: null)
                ? l10n.budgetTotal
                : category == null
                ? l10n.budgetTitle
                : categoryName(l10n, category),
          ),
          actions: [
            if (ongoing != null)
              IconButton(
                tooltip: l10n.budgetEdit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () =>
                    unawaited(openForm(context, BudgetRoute(id: budgetId))),
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: ref.read(budgetsControllerProvider.notifier).refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverList.list(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: BudgetMonthNavigator(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: overview == null
                        ? const WaitingForSync()
                        : Card(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: progress == null
                                  // The budget did not exist this month.
                                  ? Text(l10n.budgetNotThatMonth)
                                  : BudgetHero(
                                      progress: progress,
                                      overview: overview,
                                    ),
                            ),
                          ),
                  ),
                  if (current != null && ongoing != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: BudgetAlertsTile(
                        progress: ongoing,
                        spaceId: current.spaceId,
                      ),
                    ),
                  if (months.length > 1) ...[
                    SectionHeader(
                      title: l10n.budgetLastMonths,
                      padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
                    ),
                    MonthBars(
                      months: [
                        for (final item in months)
                          MonthBar(
                            label: l10n.formatShortMonth(item.month.key),
                            value: item.cents,
                            selected: item.month == month,
                            semanticLabel: l10n.transactionsMonthSpent(
                              l10n.formatMonth(item.month.key, today),
                              context.money(Money.eur(item.cents)),
                            ),
                          ),
                      ],
                      onTap: (index) => ref
                          .read(budgetMonthOffsetProvider.notifier)
                          .show(months[index].month),
                    ),
                  ],
                  SectionHeader(
                    title: l10n.transactionsTitle,
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                  ),
                  if (yearly > 0)
                    ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                      leading: const CircleAvatar(
                        child: Icon(Icons.event_repeat_outlined, size: 20),
                      ),
                      title: Text(l10n.budgetYearlyShare),
                      trailing: Text(
                        context.money(-Money.eur(yearly)),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      onTap: () => unawaited(
                        const ProvisionsRoute().push<void>(context),
                      ),
                    )
                  else if (operations.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(l10n.budgetNoSpending),
                    ),
                ],
              ),
              SliverList.builder(
                itemCount: operations.length,
                itemBuilder: (context, index) {
                  final transaction = operations[index];
                  final counted = Money(
                    -spent(transaction, categoryId: categoryId),
                    transaction.amount.currency,
                  );
                  return TransactionTile(
                    key: ValueKey(transaction.id),
                    transaction: transaction,
                    part: counted,
                    showAccount: false,
                    showDate: true,
                  );
                },
              ),
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 32)
                    .aboveNavigationBar(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
