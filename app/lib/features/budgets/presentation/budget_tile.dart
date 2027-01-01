import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/presentation/budget_labels.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// What a budget still allows each day, today included; `null` when nothing
/// is left, or outside of its month.
Money? leftPerDay(
  BudgetProgress progress,
  BudgetOverview overview,
  DateTime today,
) {
  final left = progress.remaining;
  final days = daysLeftIn(overview, today);
  return days == null || days < 2 || left.isZero || left.isNegative
      ? null
      : Money(left.cents ~/ days, left.currency);
}

/// What is left of a budget and how it goes, as words.
String budgetLeftText(
  BuildContext context,
  BudgetProgress progress,
  BudgetOverview overview,
  DateTime today,
) {
  final l10n = context.l10n;
  final left = progress.remaining;
  if (left.isNegative) return l10n.budgetOver(context.money(-left));
  final perDay = leftPerDay(progress, overview, today);
  return perDay == null
      ? l10n.budgetLeft(context.money(left))
      : l10n.budgetLeftPerDay(context.money(left), context.roundMoney(perDay));
}

/// How a budget goes, or how it ended: the rhythm only means something
/// while the month runs.
String budgetStatusText(
  AppLocalizations l10n,
  BudgetStatus status,
  BudgetOverview overview,
  DateTime today,
) {
  if (status == BudgetStatus.over || daysLeftIn(overview, today) != null) {
    return status.label(l10n);
  }
  return today.isBefore(overview.startsOn)
      ? l10n.budgetNotStarted
      : l10n.budgetKept;
}

/// The days left in the month of [overview], [today] included; `null` for
/// another month than the current one.
int? daysLeftIn(BudgetOverview overview, DateTime today) {
  final now = DateTime.utc(today.year, today.month, today.day);
  final last = overview.endsOn;
  final first = overview.startsOn;
  final end = DateTime.utc(last.year, last.month, last.day);
  if (now.isAfter(end) ||
      now.isBefore(DateTime.utc(first.year, first.month, first.day))) {
    return null;
  }
  return end.difference(now).inDays + 1;
}

/// The share of the month of [overview] elapsed at the end of [today];
/// `null` for another month than the current one.
double? elapsedShareOf(BudgetOverview overview, DateTime today) {
  final left = daysLeftIn(overview, today);
  if (left == null) return null;
  final last = overview.endsOn;
  final first = overview.startsOn;
  final length =
      DateTime.utc(
        last.year,
        last.month,
        last.day,
      ).difference(DateTime.utc(first.year, first.month, first.day)).inDays +
      1;
  return (length - left + 1) / length;
}

/// The stroke of a budget and the notch of today.
class BudgetPace extends ConsumerWidget {
  /// Creates the bar.
  const new({
    required this.progress,
    required this.overview,
    this.height = 8,
    super.key,
  });

  /// The budget.
  final BudgetProgress progress;

  /// Its month.
  final BudgetOverview overview;

  /// The thickness of the stroke.
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider);
    final status = progress.status(
      today: today,
      startsOn: overview.startsOn,
      endsOn: overview.endsOn,
    );
    final pace = elapsedShareOf(overview, today);
    return PaceBar(
      share: status == BudgetStatus.over ? 1 : max(0, progress.spentShare),
      pace: pace,
      color: status.color(context.zeniColors),
      height: height,
      semanticLabel: context.l10n.budgetPace(
        context.money(progress.spent),
        context.money(progress.available),
        ((pace ?? 1) * 100).round(),
      ),
    );
  }
}

/// A budget: what is left, the stroke of what is spent and the notch of
/// today.
class BudgetTile extends ConsumerWidget {
  /// Creates the tile.
  const new({
    required this.progress,
    required this.overview,
    required this.onTap,
    super.key,
  });

  /// The budget.
  final BudgetProgress progress;

  /// Its month.
  final BudgetOverview overview;

  /// Shows what it is made of.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final today = ref.watch(clockProvider);
    final category = ref.watch(
      categoriesByIdProvider.select((map) => map[progress.categoryId]),
    );
    final status = progress.status(
      today: today,
      startsOn: overview.startsOn,
      endsOn: overview.endsOn,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
        child: Row(
          children: [
            if (category == null)
              const CircleAvatar(child: Icon(Icons.all_inclusive, size: 20))
            else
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
                          category == null
                              ? l10n.budgetTotal
                              : categoryName(l10n, category),
                          style: theme.textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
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
                  const SizedBox(height: 6),
                  BudgetPace(progress: progress, overview: overview),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        status.icon,
                        size: 16,
                        color: status.color(context.zeniColors),
                        semanticLabel: budgetStatusText(
                          l10n,
                          status,
                          overview,
                          today,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          budgetLeftText(context, progress, overview, today),
                          style: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
