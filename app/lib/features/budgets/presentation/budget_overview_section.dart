import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The budget month shown on the home screen: what came in, went out and
/// was saved, then the budgets, the savings goal and the projects.
class BudgetOverviewSection extends ConsumerWidget {
  /// Creates the section.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final month = ref.watch(shownBudgetMonthProvider);
    if (month == null) return const SizedBox.shrink();
    final overview = ref.watch(budgetOverviewProvider).value;
    final offset = ref.watch(budgetMonthOffsetProvider);
    final offsetNotifier = ref.read(budgetMonthOffsetProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: l10n.budgetPreviousMonth,
              icon: const Icon(Icons.chevron_left),
              onPressed: offsetNotifier.previous,
            ),
            Expanded(
              child: InkWell(
                onTap: offset == 0 ? null : offsetNotifier.reset,
                child: Column(
                  children: [
                    Text(
                      toBeginningOfSentenceCase(
                        DateFormat.yMMMM(l10n.localeName).format(month.key),
                        l10n.localeName,
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                    if (overview != null)
                      Text(
                        l10n.budgetMonthRange(
                          l10n.formatDate(overview.startsOn),
                          l10n.formatDate(overview.endsOn),
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.budgetNextMonth,
              icon: const Icon(Icons.chevron_right),
              onPressed: offsetNotifier.next,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Nothing until the month is fetched; the pull to refresh shows the
        // progress.
        if (overview != null) ..._content(context, ref, overview),
      ],
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    BudgetOverview overview,
  ) {
    final l10n = context.l10n;
    final today = ref.watch(clockProvider);
    return [
      for (final summary in overview.summaries) _SummaryCard(summary),
      if (overview.totalBudget case final total?)
        _BudgetTile(progress: total, overview: overview, today: today),
      for (final budget in overview.categoryBudgets)
        _BudgetTile(progress: budget, overview: overview, today: today),
      if (overview.monthlyGoal case final goal?) _GoalTile(goal),
      for (final project in overview.projects) _GoalTile(project),
      if (overview.hasNoTargets)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l10n.budgetsEmpty, textAlign: TextAlign.center),
        ),
      const SizedBox(height: 8),
      Center(
        child: FilledButton.tonalIcon(
          icon: const Icon(Icons.add),
          label: Text(l10n.budgetAdd),
          onPressed: () => _showCreateSheet(context),
        ),
      ),
    ];
  }

  static Future<void> _showCreateSheet(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) {
          final l10n = sheetContext.l10n;
          void open(void Function() go) {
            Navigator.of(sheetContext).pop();
            go();
          }

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  child: Text(
                    l10n.budgetCreateQuestion,
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.speed_outlined),
                  title: Text(l10n.budgetCreateLimit),
                  onTap: () => open(() => const BudgetRoute().go(context)),
                ),
                ListTile(
                  leading: const Icon(Icons.savings_outlined),
                  title: Text(l10n.budgetCreateSave),
                  onTap: () => open(() => const SavingsGoalRoute().go(context)),
                ),
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(l10n.budgetCreateProject),
                  onTap: () => open(() => const ProjectRoute().go(context)),
                ),
              ],
            ),
          );
        },
      );
}

class _SummaryCard extends StatelessWidget {
  const new(this.summary);

  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    Widget figure(String label, Money amount) => Expanded(
      child: Column(
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(l10n.formatMoney(amount), style: theme.textTheme.titleMedium),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            figure(l10n.monthSpent, summary.spent),
            figure(l10n.monthIncome, summary.income),
            figure(l10n.monthSaved, summary.saved),
          ],
        ),
      ),
    );
  }
}

class _BudgetTile extends ConsumerWidget {
  const new({
    required this.progress,
    required this.overview,
    required this.today,
  });

  final BudgetProgress progress;
  final BudgetOverview overview;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final category = progress.categoryId == null
        ? null
        : ref.watch(categoriesByIdProvider)[progress.categoryId];
    final status = progress.status(
      today: today,
      startsOn: overview.startsOn,
      endsOn: overview.endsOn,
    );
    final color = switch (status) {
      BudgetStatus.onTrack => Colors.green,
      BudgetStatus.ahead => Colors.orange,
      BudgetStatus.over => theme.colorScheme.error,
    };
    final remaining = progress.remaining;
    return Card(
      child: ListTile(
        leading: category == null
            ? const CircleAvatar(child: Icon(Icons.functions))
            : CategoryAvatar(category: category),
        title: Text(
          category == null
              ? (progress.isTotal ? l10n.budgetTotal : '')
              : categoryName(l10n, category),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress.spentShare.clamp(0, 1),
              color: color,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.budgetSpentOf(
                l10n.formatMoney(progress.spent),
                l10n.formatMoney(progress.available),
              ),
            ),
            Text(
              remaining.isNegative
                  ? l10n.budgetOver(l10n.formatMoney(-remaining))
                  : l10n.budgetLeft(l10n.formatMoney(remaining)),
              style: TextStyle(color: remaining.isNegative ? color : null),
            ),
            if (!progress.carried.isZero)
              Text(l10n.budgetCarried(l10n.formatMoney(progress.carried))),
          ],
        ),
        onTap: () => BudgetRoute(id: progress.budgetId).go(context),
      ),
    );
  }
}

class _GoalTile extends StatelessWidget {
  const new(this.goal);

  final SavingsGoalProgress goal;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final effort = goal.monthlyEffort;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(
            goal.isProject ? Icons.flag_outlined : Icons.savings_outlined,
          ),
        ),
        title: Text(goal.isProject ? goal.name ?? '' : l10n.savingsGoalTitle),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: goal.savedShare.clamp(0, 1),
              color: goal.reached ? Colors.green : null,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.budgetSpentOf(
                l10n.formatMoney(goal.saved),
                l10n.formatMoney(goal.target),
              ),
            ),
            if (goal.dueOn case final dueOn?)
              Text(l10n.projectDue(l10n.formatDate(dueOn))),
            if (goal.reached)
              Text(l10n.goalReached)
            else if (effort != null)
              Text(l10n.projectMonthlyEffort(l10n.formatMoney(effort))),
          ],
        ),
        onTap: () => goal.isProject
            ? ProjectRoute(id: goal.goalId).go(context)
            : const SavingsGoalRoute().go(context),
      ),
    );
  }
}
