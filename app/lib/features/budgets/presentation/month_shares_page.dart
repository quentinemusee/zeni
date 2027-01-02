import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/share_ring.dart';
import 'package:zeni/core/ui/visible_on.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/budgets/domain/entities/month_shares.dart';
import 'package:zeni/features/budgets/presentation/budgets_page.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/budgets/presentation/month_shares_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The icon of the spending by category.
const IconData monthSharesIcon = Icons.donut_large_outlined;

/// The color of [category] on the ring: its own, or a neutral one.
Color _ringColor(BuildContext context, Category? category) {
  final scheme = Theme.of(context).colorScheme;
  final color = categoryColor(category?.color);
  return color == null
      ? scheme.outline
      : visibleOn(scheme.surfaceContainerLow, color);
}

/// Where the month shown goes, on one line of the budgets: it opens the ring
/// of the categories. Nothing while nothing was spent.
class MonthSharesTile extends ConsumerWidget {
  /// Creates the line.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = ref.watch(monthSharesProvider)?.shares.firstOrNull;
    if (first == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final category = ref.watch(categoriesByIdProvider)[first.categoryId];
    return ListTile(
      leading: Icon(monthSharesIcon, color: context.zeniColors.jade),
      title: Text(l10n.sharesTitle),
      subtitle: category == null
          ? null
          : Text(
              l10n.sharesFirst(
                categoryName(l10n, category),
                l10n.percent(first.percent),
              ),
            ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(openInTab(context, const MonthSharesRoute())),
    );
  }
}

/// Where the month shown in the budgets went: a ring cut by main category,
/// then each of them with its amount. A category leads to its page, the
/// arrows to the months around.
class MonthSharesPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shares = ref.watch(monthSharesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sharesTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          16,
          0,
          16,
          32,
        ).aboveNavigationBar(context),
        children: [
          const BudgetMonthNavigator(),
          const SizedBox(height: 8),
          if (ref.watch(budgetOverviewProvider).value case final overview?)
            CurrencySwitch.ofMonth(overview),
          if (shares == null)
            const WaitingForSync()
          else
            ..._content(context, ref, shares),
        ],
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    MonthShares shares,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final categories = ref.watch(categoriesByIdProvider);
    final currency = ref.watch(shownMonthCurrencyProvider);
    String money(int cents) => context.shortMoney(Money(cents, currency));
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: [
              MergeSemantics(
                child: ShareRing(
                  parts: [
                    for (final share in shares.shares)
                      (
                        share.cents,
                        _ringColor(context, categories[share.categoryId]),
                      ),
                  ],
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        child: Text(
                          money(shares.cents),
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      Text(l10n.monthSpent, style: muted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (shares.shares.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            l10n.sharesEmpty,
            style: muted,
            textAlign: TextAlign.center,
          ),
        )
      else
        Card(
          child: Column(
            children: [
              for (final share in shares.shares)
                _ShareRow(
                  share: share,
                  category: categories[share.categoryId],
                  amount: money(share.cents),
                ),
            ],
          ),
        ),
    ];
  }
}

class _ShareRow extends StatelessWidget {
  const new({
    required this.share,
    required this.category,
    required this.amount,
  });

  final MonthShare share;
  final Category? category;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final category = this.category;
    final figures = theme.textTheme.bodyLarge?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ListTile(
      leading: CategoryAvatar(category: category),
      title: Text(
        category == null
            ? l10n.categoryNameOther
            : categoryName(l10n, category),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(l10n.percent(share.percent)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: _ringColor(context, category),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Text(amount, style: figures),
        ],
      ),
      onTap: category == null
          ? null
          : () => unawaited(
              openInTab(
                context,
                CategorySpendingRoute(categoryId: category.id),
              ),
            ),
    );
  }
}
