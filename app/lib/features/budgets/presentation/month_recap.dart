import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/month_recap_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The icon of a month that is over.
const IconData recapIcon = Icons.auto_stories_outlined;

/// Tells that [month] is over: « Novembre est terminé ».
String monthOverText(AppLocalizations l10n, BudgetMonth month) =>
    l10n.monthOver(_nameOf(l10n, month).capitalized);

/// The name of a [month] that is not a year away.
String _nameOf(AppLocalizations l10n, BudgetMonth month) =>
    l10n.formatMonth(month.key, month.key);

/// Opens the budgets on [month]: how it goes, or how it went.
void showBudgetMonth(BuildContext context, WidgetRef ref, BudgetMonth month) {
  ref.read(budgetMonthOffsetProvider.notifier).show(month);
  const BudgetsRoute().go(context);
}

/// How a month that is over went, in a few words: what is left of it, how
/// the spending compares with the months before, whether the limits held.
class MonthStory extends ConsumerStatefulWidget {
  /// Creates the story of [recap].
  const new({
    required this.recap,
    required this.summary,
    required this.overview,
    super.key,
  });

  /// The month against the ones before it.
  final MonthRecap recap;

  /// What came in and went out.
  final MonthSummary summary;

  /// The limits.
  final BudgetOverview overview;

  @override
  ConsumerState<MonthStory> createState() => _MonthStoryState();
}

class _MonthStoryState extends ConsumerState<MonthStory> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _remember();
  }

  @override
  void didUpdateWidget(MonthStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    _remember();
  }

  /// Once the story of the last month has been on the screen, nothing asks
  /// to come and see it any more.
  void _remember() {
    // The tabs behind the one shown have their animations stopped.
    if (!TickerMode.valuesOf(context).enabled) return;
    final BudgetOverview(:spaceId, :month) = widget.overview;
    if (ref.read(currentBudgetMonthProvider)?.previous != month) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(monthSeenProvider(spaceId, month).notifier).see();
    });
  }

  @override
  Widget build(BuildContext context) {
    final MonthSummary(:income, :spent, :currency) = widget.summary;
    if (income.isZero && spent.isZero) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.zeniColors;
    final muted = theme.colorScheme.onSurfaceVariant;

    final left = income - spent;
    final members = ref
        .watch(spaceMembersProvider(widget.overview.spaceId))
        .value;
    final headline = income.isZero && !spent.isNegative
        ? (members?.length ?? 1) > 1
              ? l10n.recapSpentTogether(context.roundMoney(spent))
              : l10n.recapSpent(context.roundMoney(spent))
        : left.isNegative
        ? l10n.recapOverspent(context.roundMoney(-left))
        : l10n.recapKept(context.roundMoney(left));

    final MonthRecap(:references, :difference) = widget.recap;
    final amount = context.roundMoney(Money(difference.abs(), currency));
    final only = references.length == 1
        ? _nameOf(l10n, references.single)
        : null;
    // The limits are in the main currency: they say nothing of another one.
    final limits = [
      for (final budget in widget.overview.budgets)
        if (budget.amount.currency == currency) budget,
    ];
    final exceeded = limits.where((b) => b.remaining.isNegative).length;
    final lines = [
      if (references.isNotEmpty)
        switch (difference) {
          0 => (
            icon: Icons.trending_flat,
            color: muted,
            text: only == null ? l10n.recapSame : l10n.recapSameAs(only),
          ),
          > 0 => (
            icon: Icons.trending_up,
            color: colors.amber,
            text: only == null
                ? l10n.recapMore(amount)
                : l10n.recapMoreThan(amount, only),
          ),
          _ => (
            icon: Icons.trending_down,
            color: colors.jade,
            text: only == null
                ? l10n.recapLess(amount)
                : l10n.recapLessThan(amount, only),
          ),
        },
      if (limits.isNotEmpty)
        if (exceeded == 0)
          (
            icon: Icons.check_circle_outline,
            color: colors.jade,
            text: l10n.recapLimitsHeld(limits.length),
          )
        else
          (
            icon: Icons.error_outline,
            color: colors.vermilion,
            text: limits.length == 1
                ? l10n.recapLimitExceeded
                : l10n.recapLimitsExceeded(exceeded, limits.length),
          ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            headline,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          for (final (:icon, :color, :text) in lines)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The categories that cost more or less than usual in a month that is
/// over.
class MonthChanges extends StatelessWidget {
  /// Creates the list of what changed in [recap].
  const new({required this.recap, required this.currency, super.key});

  /// The month against the ones before it.
  final MonthRecap recap;

  /// The currency of its amounts.
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final MonthRecap(:changes, :references) = recap;
    final only = references.length == 1
        ? _nameOf(l10n, references.single)
        : null;
    return CategoryChanges(
      changes: changes,
      currency: currency,
      legend: only?.capitalized ?? l10n.recapAverage(references.length),
      detail: (amount, usual) => only == null
          ? l10n.recapCategoryAverage(amount, usual)
          : l10n.recapCategoryAgainst(amount, usual, only),
    );
  }
}

/// Categories that cost more or less than before, on one scale; each leads
/// to what it is made of.
class CategoryChanges extends ConsumerWidget {
  /// Creates the list of [changes].
  const new({
    required this.changes,
    required this.currency,
    required this.legend,
    required this.detail,
    super.key,
  });

  /// What each category cost, and what it used to.
  final List<CategoryChange> changes;

  /// The currency of the amounts.
  final Currency currency;

  /// What the notch of the bars stands for.
  final String legend;

  /// Tells what a category cost, against what it used to.
  final String Function(String amount, String usual) detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesByIdProvider);
    final scale = changes.fold(
      1,
      (top, change) => max(top, max(change.cents, change.usual)),
    );
    return Card(
      child: Column(
        children: [
          for (final change in changes)
            if (categories[change.categoryId] case final category?)
              _ChangeTile(
                change: change,
                category: category,
                currency: currency,
                scale: scale,
                detail: detail,
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(
              children: [
                // The notch of the bars.
                Container(
                  width: 3,
                  height: 14,
                  decoration: BoxDecoration(
                    color: context.zeniColors.ink,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    legend,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A category: how much more or less it cost, as words and as a stroke whose
/// notch is what it usually costs.
class _ChangeTile extends StatelessWidget {
  const new({
    required this.change,
    required this.category,
    required this.currency,
    required this.scale,
    required this.detail,
  });

  final CategoryChange change;
  final Category category;
  final Currency currency;

  /// What a whole bar is worth, in cents.
  final int scale;

  /// Tells what it cost, against what it used to.
  final String Function(String amount, String usual) detail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final CategoryChange(:cents, :usual, :difference) = change;
    final more = difference > 0;
    final color = more ? context.zeniColors.amber : context.zeniColors.jade;
    String money(int cents) => context.roundMoney(Money(cents, currency));
    return InkWell(
      onTap: () => unawaited(
        openInTab(context, CategorySpendingRoute(categoryId: category.id)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
        child: Row(
          children: [
            CategoryAvatar(category: category),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          categoryName(l10n, category),
                          style: theme.textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        more ? Icons.trending_up : Icons.trending_down,
                        size: 16,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        more
                            ? l10n.recapCategoryMore(money(difference))
                            : l10n.recapCategoryLess(money(-difference)),
                        style: muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  PaceBar(
                    share: max(0, cents / scale),
                    pace: max(0, usual / scale),
                    color: color,
                  ),
                  const SizedBox(height: 6),
                  Text(detail(money(cents), money(usual)), style: muted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The expenses unlike the others of their category.
class UnusualExpenses extends ConsumerWidget {
  /// Creates the list of those of [recap].
  const new({required this.recap, required this.currency, super.key});

  /// The month against the ones before it.
  final MonthRecap recap;

  /// The currency the month is told in.
  final Currency currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spent = ref.watch(spentCentsProvider(currency));
    return Card(
      child: Column(
        children: [
          for (final expense in recap.unusual)
            TransactionTile(
              key: ValueKey(expense.id),
              transaction: expense,
              part: Money(-spent(expense), expense.amount.currency),
              showAccount: false,
              showDate: true,
            ),
        ],
      ),
    );
  }
}
