import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/presentation/budget_labels.dart';
import 'package:zeni/features/budgets/presentation/budget_tile.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/budgets/presentation/month_recap_providers.dart';
import 'package:zeni/features/budgets/presentation/month_shares_page.dart';
import 'package:zeni/features/budgets/presentation/months_page.dart';
import 'package:zeni/features/late_changes/presentation/figures_without.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/waiting_requests.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// A month of budgets: what came in, went out and was saved, the limits
/// that need attention first, then the goals and the yearly expenses. Once
/// the month is over, how it went comes first.
class BudgetsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends ConsumerState<BudgetsPage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Another month starts with what matters most.
    ref.listen(shownBudgetMonthProvider, (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    final overview = ref.watch(budgetOverviewProvider).value;
    final recap = ref.watch(monthRecapProvider);
    // The main currency first; how the month went, and what one usually
    // costs, are told in one currency.
    final main = ref.watch(mainCurrencyProvider);
    final told = ref.watch(shownMonthCurrencyProvider);
    // They tell what comes next, not how a month went.
    final provisions = recap == null
        ? ref.watch(provisionsProvider).value ?? const <Provision>[]
        : const <Provision>[];
    final noTargets =
        overview != null && overview.hasNoTargets && provisions.isEmpty;
    final invitation = EmptyState(
      icon: Icons.explore_outlined,
      title: l10n.budgetsEmptyTitle,
      text: l10n.budgetsEmpty,
      action: l10n.budgetAdd,
      onAction: () => unawaited(showCreateBudget(context)),
    );
    final controller = ref.read(budgetsControllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.budgetTitle),
        actions: [
          IconButton(
            tooltip: l10n.budgetAdd,
            icon: const Icon(Icons.add),
            onPressed: () => unawaited(showCreateBudget(context)),
          ),
        ],
      ),
      body: RefreshPlaceholders(
        onRefresh: controller.refresh,
        child: ListView(
          key: const PageStorageKey('budgets'),
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            const BudgetMonthNavigator(),
            FiguresWithout(
              spaceId: ref.watch(currentSpaceProvider).value?.id,
              alignment: AlignmentDirectional.center,
            ),
            const SizedBox(height: 8),
            if (overview == null)
              const WaitingForSync()
            else ...[
              if (recap != null) CurrencySwitch.ofMonth(overview),
              for (final currency in overview.currencies(main)) ...[
                if (currency != overview.currencies(main).first)
                  const SizedBox(height: 8),
                _Summary(
                  summary: overview.summaryIn(currency)!,
                  overview: overview,
                  recap: currency == told ? recap : null,
                  months: currency == told,
                ),
              ],
              if (overview.uncounted.isNotEmpty)
                _Uncounted(amounts: overview.uncounted),
              if (overview.totalBudget case final total?) ...[
                const SizedBox(height: 12),
                _Total(progress: total, overview: overview),
              ],
              if (recap == null && noTargets) invitation,
              if (recap == null)
                const WaitingRequests(
                  kinds: {SpaceRequestKind.budget, SpaceRequestKind.provision},
                ),
              if (recap != null && recap.changes.isNotEmpty) ...[
                SectionHeader(title: l10n.recapChanges),
                MonthChanges(recap: recap, currency: told),
              ],
              if (recap != null && recap.unusual.isNotEmpty) ...[
                SectionHeader(title: l10n.recapUnusual),
                UnusualExpenses(recap: recap, currency: told),
              ],
              if (overview.categoryBudgets.isNotEmpty) ...[
                SectionHeader(title: l10n.budgetByCategory),
                Card(
                  child: Column(
                    children: [
                      for (final budget in overview.byRisk(
                        ref.watch(clockProvider),
                      ))
                        BudgetTile(
                          key: ValueKey(budget.budgetId),
                          progress: budget,
                          overview: overview,
                          onTap: () => _openBudget(context, budget.budgetId),
                        ),
                    ],
                  ),
                ),
              ],
              if (overview.goals.isNotEmpty) ...[
                SectionHeader(title: l10n.budgetGoals),
                Card(
                  child: Column(
                    children: [
                      for (final goal in [
                        ?overview.monthlyGoal,
                        ...overview.projects,
                      ])
                        _GoalTile(goal: goal),
                    ],
                  ),
                ),
              ],
              if (recap != null && noTargets) invitation,
            ],
            if (provisions.isNotEmpty) ...[
              SectionHeader(
                title: l10n.budgetYearly,
                action: l10n.seeAll,
                onAction: () =>
                    unawaited(const ProvisionsRoute().push<void>(context)),
              ),
              Card(
                child: Column(
                  children: [
                    for (final provision in provisions)
                      _ProvisionTile(provision: provision),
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

/// What the month spent in other currencies than the main one: no budget
/// counts it, and nothing is converted.
class _Uncounted extends StatelessWidget {
  const new({required this.amounts});

  final List<Money> amounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.uncountedSpending(
                amounts.map((amount) => context.money(amount)).join(', '),
              ),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows what a budget is made of.
void _openBudget(BuildContext context, String budgetId) =>
    unawaited(openInTab(context, BudgetDetailRoute(budgetId: budgetId)));

/// The month shown, and the ones around it.
class BudgetMonthNavigator extends ConsumerWidget {
  /// Creates the navigator.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final month = ref.watch(shownBudgetMonthProvider);
    if (month == null) return const SizedBox.shrink();
    final overview = ref.watch(budgetOverviewProvider).value;
    final offset = ref.watch(budgetMonthOffsetProvider);
    final notifier = ref.read(budgetMonthOffsetProvider.notifier);
    return Row(
      children: [
        IconButton(
          tooltip: l10n.budgetPreviousMonth,
          icon: const Icon(Icons.chevron_left),
          onPressed: notifier.previous,
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: offset == 0 ? null : notifier.reset,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  Text(
                    l10n
                        .formatMonth(month.key, ref.watch(clockProvider))
                        .capitalized,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (overview != null)
                    Text(
                      l10n.budgetMonthRange(
                        l10n.formatShortDate(overview.startsOn),
                        l10n.formatShortDate(overview.endsOn),
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: l10n.budgetNextMonth,
          icon: const Icon(Icons.chevron_right),
          onPressed: notifier.next,
        ),
      ],
    );
  }
}

/// What came in, went out and was saved, under how the month went once it is
/// over. Each figure leads to what it is made of.
class _Summary extends ConsumerWidget {
  const new({
    required this.summary,
    required this.overview,
    required this.months,
    this.recap,
  });

  final MonthSummary summary;
  final BudgetOverview overview;
  final MonthRecap? recap;

  /// Whether it ends with what a month usually costs.
  final bool months;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    void show(TransactionChoice choice) {
      ref.read(transactionFilterStateProvider.notifier)
        ..reset()
        ..showMonth(overview.month)
        ..choose(choice);
      const TransactionsRoute().go(context);
    }

    final figures = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Figure(
            label: l10n.monthSpent,
            amount: summary.spent,
            onTap: () => show(TransactionChoice.spending),
          ),
          _Figure(
            label: l10n.monthIncome,
            amount: summary.income,
            onTap: () => show(TransactionChoice.income),
          ),
          _Figure(label: l10n.monthSaved, amount: summary.saved),
        ],
      ),
    );
    final recap = this.recap;
    if (recap == null) {
      return Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            figures,
            const MonthSharesTile(),
            if (months) const MonthsTile(),
          ],
        ),
      );
    }
    final month = overview.month;
    final toSort = ref.watch(toSortInMonthProvider(month));
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonthStory(recap: recap, summary: summary, overview: overview),
          figures,
          if (toSort > 0)
            ListTile(
              leading: Icon(
                Icons.style_outlined,
                color: context.zeniColors.jade,
              ),
              title: Text(l10n.transactionsToSort(toSort)),
              subtitle: Text(l10n.recapSortHint),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(
                openForm(
                  context,
                  QuickSortRoute(month: month.key),
                  keeps: 'sort',
                ),
              ),
            ),
          const MonthSharesTile(),
          if (months) const MonthsTile(),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const new({required this.label, required this.amount, this.onTap});

  final String label;
  final Money amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          child: Column(
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.shortMoney(amount),
                  maxLines: 1,
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The limit of the whole month.
class _Total extends ConsumerWidget {
  const new({required this.progress, required this.overview});

  final BudgetProgress progress;
  final BudgetOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    child: InkWell(
      onTap: () => _openBudget(context, progress.budgetId),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: BudgetHero(
          title: context.l10n.budgetTotal,
          progress: progress,
          overview: overview,
        ),
      ),
    ),
  );
}

/// A budget in large: what is left, how it goes, and the stroke.
class BudgetHero extends ConsumerWidget {
  /// Creates the figures.
  const new({
    required this.progress,
    required this.overview,
    this.title,
    super.key,
  });

  /// The name of the budget, when nothing else tells it.
  final String? title;

  /// The budget.
  final BudgetProgress progress;

  /// Its month.
  final BudgetOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final today = ref.watch(clockProvider);
    final status = progress.status(
      today: today,
      startsOn: overview.startsOn,
      endsOn: overview.endsOn,
    );
    final perDay = leftPerDay(progress, overview, today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) Text(title, style: muted),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              progress.remaining.isNegative
                  ? l10n.budgetOver(context.money(-progress.remaining))
                  : l10n.budgetLeft(context.money(progress.remaining)),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (perDay != null)
              Text(l10n.budgetPerDay(context.roundMoney(perDay)), style: muted),
          ],
        ),
        const SizedBox(height: 12),
        BudgetPace(progress: progress, overview: overview, height: 12),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              status.icon,
              size: 18,
              color: status.color(context.zeniColors),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                budgetStatusText(l10n, status, overview, today),
                style: muted,
              ),
            ),
            Text(
              l10n.budgetSpentOf(
                context.shortMoney(progress.spent),
                context.shortMoney(progress.available),
              ),
              style: muted?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (!progress.carried.isZero) ...[
          const SizedBox(height: 4),
          Text(
            l10n.budgetCarried(context.money(progress.carried, signed: true)),
            style: muted,
          ),
        ],
      ],
    );
  }
}

/// The monthly savings, or a project.
class _GoalTile extends StatelessWidget {
  const new({required this.goal});

  final SavingsGoalProgress goal;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.zeniColors;
    final effort = goal.monthlyEffort;
    return _ProgressTile(
      icon: goal.isProject ? Icons.flag_outlined : Icons.savings_outlined,
      title: goal.isProject ? goal.name ?? '' : l10n.savingsGoalTitle,
      saved: goal.saved,
      target: goal.target,
      share: goal.savedShare,
      color: colors.indigo,
      done: goal.reached,
      details: [
        if (goal.dueOn case final dueOn?)
          l10n.projectDue(l10n.formatDate(dueOn)),
        if (goal.reached)
          l10n.goalReached
        else if (effort != null)
          l10n.projectMonthlyEffort(context.roundMoney(effort)),
      ],
      onTap: () => unawaited(
        goal.isProject
            ? openForm(context, ProjectRoute(id: goal.goalId))
            : openForm(context, const SavingsGoalRoute()),
      ),
    );
  }
}

/// A yearly expense and what is put aside for it.
class _ProvisionTile extends ConsumerWidget {
  const new({required this.provision});

  final Provision provision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final upcoming = provision.upcoming;
    final category = ref.watch(categoriesByIdProvider)[provision.categoryId];
    return _ProgressTile(
      icon: category == null
          ? Icons.event_repeat_outlined
          : categoryIcon(category),
      title: provision.name,
      saved: upcoming?.reserved ?? Money.zero(provision.amount.currency),
      target: provision.amount,
      share: upcoming == null || provision.amount.cents <= 0
          ? 0
          : upcoming.reserved.cents / provision.amount.cents,
      color: context.zeniColors.indigo,
      done: false,
      details: [
        if (upcoming != null)
          l10n.formatDue(upcoming.dueOn, ref.watch(clockProvider)).capitalized,
        if (!provision.share.isZero)
          l10n.provisionShare(context.shortMoney(provision.share)),
      ],
      onTap: () =>
          unawaited(openForm(context, ProvisionRoute(id: provision.id))),
    );
  }
}

/// Something that fills up month after month.
class _ProgressTile extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.saved,
    required this.target,
    required this.share,
    required this.color,
    required this.done,
    required this.details,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final Money saved;
  final Money target;
  final double share;
  final Color color;
  final bool done;
  final List<String> details;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final amounts = l10n.budgetSpentOf(
      context.shortMoney(saved),
      context.shortMoney(target),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.16),
              foregroundColor: color,
              child: Icon(done ? Icons.check : icon, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: theme.textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        amounts,
                        style: muted?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  PaceBar(share: share, color: color),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(details.join(' · '), style: muted),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks what the user wants to do, in their words, rather than which kind of
/// budget to create.
Future<void> showCreateBudget(BuildContext context) async {
  if (ReadOnly.refuses(context)) return;
  await showSheet<void>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      Widget option(
        IconData icon,
        String title,
        String hint,
        Future<void> Function() open,
      ) => ListTile(
        leading: CircleAvatar(child: Icon(icon, size: 20)),
        title: Text(title),
        subtitle: Text(hint),
        onTap: () {
          Navigator.of(sheetContext).pop();
          unawaited(open());
        },
      );

      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.budgetCreateQuestion,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
            ),
            option(
              Icons.speed_outlined,
              l10n.budgetCreateLimit,
              l10n.budgetCreateLimitHint,
              () => openForm(context, const BudgetRoute()),
            ),
            option(
              Icons.savings_outlined,
              l10n.budgetCreateSave,
              l10n.budgetCreateSaveHint,
              () => openForm(context, const SavingsGoalRoute()),
            ),
            option(
              Icons.flag_outlined,
              l10n.budgetCreateProject,
              l10n.budgetCreateProjectHint,
              () => openForm(context, const ProjectRoute()),
            ),
            option(
              Icons.event_repeat_outlined,
              l10n.budgetCreateYearly,
              l10n.budgetCreateYearlyHint,
              () => openForm(context, const ProvisionRoute()),
            ),
          ],
        ),
      );
    },
  );
}
