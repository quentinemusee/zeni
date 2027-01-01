import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/closes_when_gone.dart';
import 'package:zeni/core/ui/month_bars.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/budgets/domain/entities/spending_month.dart';
import 'package:zeni/features/budgets/presentation/budget_spending.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_page.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/budgets/presentation/month_recap_providers.dart';
import 'package:zeni/features/notifications/presentation/budget_alerts.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// What a budget, or what is spent in a category, is made of: how the month
/// goes, the months before, and the operations behind the figure.
class BudgetDetailPage extends ConsumerWidget {
  /// Creates the page of [budgetId].
  const new({required String this.budgetId, super.key}) : categoryId = null;

  /// Creates the page of [categoryId], whether a budget limits it or not.
  const new ofCategory({required String this.categoryId, super.key})
    : budgetId = null;

  /// The budget; null for the page of a category.
  final String? budgetId;

  /// The category; null for the page of a budget.
  final String? categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final overview = ref.watch(budgetOverviewProvider).value;
    // A budget is in the main currency; a category is told in the one of the
    // months that led to it, and its budget says nothing of another one.
    final main = ref.watch(mainCurrencyProvider);
    final told = budgetId == null ? ref.watch(figuresCurrencyProvider) : main;
    BudgetProgress? budgetIn(BudgetOverview? overview) => overview?.budgets
        .where(
          (budget) => budgetId == null
              ? budget.categoryId == this.categoryId &&
                    budget.amount.currency == told
              : budget.budgetId == budgetId,
        )
        .firstOrNull;
    final progress = budgetIn(overview);
    final currency = progress?.amount.currency ?? told;
    // A budget that ended is still part of the months before.
    final current = ref.watch(currentBudgetOverviewProvider).value;
    final ongoing = budgetIn(current);
    // The name stays while another month loads.
    final subject = switch (budgetId) {
      final id? => ref.watch(subjectOfBudgetProvider(id)),
      null => (categoryId: this.categoryId),
    };
    final categoryId = subject?.categoryId;
    final category = ref.watch(categoriesByIdProvider)[categoryId];
    final month = ref.watch(shownBudgetMonthProvider);
    final today = ref.watch(clockProvider);
    final months = subject == null
        ? const <SpendingMonth>[]
        : ref.watch(spendingMonthsProvider(categoryId, currency));
    final shown = months.where((m) => m.month == month).firstOrNull;
    final operations = shown?.transactions ?? const <AccountTransaction>[];
    final spent = ref.watch(spentCentsProvider(currency));
    final yearly = progress == null || shown == null
        ? 0
        : progress.spent.cents - shown.cents;

    return ClosesWhenGone(
      exists: current == null
          ? null
          : budgetId == null
          // Another space has other categories.
          ? category?.spaceId == current.spaceId
          : ongoing != null,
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
                onPressed: () => unawaited(
                  openForm(context, BudgetRoute(id: ongoing.budgetId)),
                ),
              ),
          ],
        ),
        body: RefreshPlaceholders(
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
                              child: progress != null
                                  ? BudgetHero(
                                      progress: progress,
                                      overview: overview,
                                    )
                                  : ongoing == null && category != null
                                  ? _NoLimit(
                                      category: category,
                                      cents: shown?.cents ?? 0,
                                      recap: ref.watch(
                                        monthAgainstOthersProvider(
                                          overview.month,
                                          currency,
                                        ),
                                      ),
                                      currency: currency,
                                      canLimit: currency == main,
                                    )
                                  // The budget did not exist this month.
                                  : Text(l10n.budgetNotThatMonth),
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
                              context.money(Money(item.cents, currency)),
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
                        context.money(-Money(yearly, currency)),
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

/// What was spent in a category without a limit, and the way to set one.
class _NoLimit extends StatelessWidget {
  const new({
    required this.category,
    required this.cents,
    required this.recap,
    required this.currency,
    required this.canLimit,
  });

  final Category category;

  /// What was spent in the month shown.
  final int cents;

  /// This month against the ones before it.
  final MonthRecap? recap;
  final Currency currency;

  /// Whether a budget would count what is told: it is in the main currency.
  final bool canLimit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final references = recap?.references ?? const [];
    final usual = context.roundMoney(
      Money(recap?.usualByCategory[category.id] ?? 0, currency),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.monthSpent, style: muted),
        Text(
          context.money(Money(cents, currency)),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (references.isNotEmpty)
          Text(
            references.length == 1
                ? l10n.spendingBefore(
                    usual,
                    l10n.formatMonth(
                      references.single.key,
                      references.single.key,
                    ),
                  )
                : l10n.spendingAverage(usual),
            style: muted,
          ),
        if (canLimit && !category.isSystem) ...[
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.speed_outlined),
            label: Text(l10n.budgetSetLimit),
            onPressed: () => unawaited(
              openForm(context, BudgetRoute(categoryId: category.id)),
            ),
          ),
        ],
      ],
    );
  }
}
