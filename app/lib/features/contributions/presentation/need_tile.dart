import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Something the joint account pays for each month; it opens it.
class NeedTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.item, super.key});

  /// What it pays for.
  final NeedItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final overview = ref.watch(currentBudgetOverviewProvider).value;
    final categories = ref.watch(categoriesByIdProvider);
    // Until the cache knows what it is, only its amount shows.
    final (
      Widget leading,
      String title,
      String subtitle,
      VoidCallback? open,
    ) = switch (item.kind) {
      NeedKind.budget => switch (overview?.budgets
          .where((budget) => budget.budgetId == item.itemId)
          .firstOrNull) {
        final budget? => (
          budget.isTotal
              ? const _Mark(Icons.donut_large_outlined)
              : CategoryAvatar(category: categories[budget.categoryId]),
          switch (categories[budget.categoryId]) {
            final category? => categoryName(l10n, category),
            null => l10n.budgetTotal,
          },
          l10n.contributionsBudget,
          () => openForm(context, BudgetRoute(id: budget.budgetId)),
        ),
        null => (
          const _Mark(Icons.donut_large_outlined),
          l10n.contributionsBudget,
          '',
          null,
        ),
      },
      NeedKind.provision => switch ((ref.watch(provisionsProvider).value ??
              const [])
          .where((provision) => provision.id == item.itemId)
          .firstOrNull) {
        final provision? => (
          const _Mark(Icons.event_repeat_outlined),
          provision.name,
          l10n.contributionsSetAside,
          () => openForm(context, ProvisionRoute(id: provision.id)),
        ),
        null => (
          const _Mark(Icons.event_repeat_outlined),
          l10n.contributionsSetAside,
          '',
          null,
        ),
      },
      NeedKind.recurring => switch ((ref.watch(transactionsProvider).value ??
              const [])
          .where((transaction) => transaction.id == item.itemId)
          .firstOrNull) {
        final transaction? => (
          CategoryAvatar(category: categories[transaction.categoryId]),
          transaction.title,
          l10n.contributionsRecurring,
          () => unawaited(showTransactionSheet(context, ref, transaction.id)),
        ),
        null => (
          const _Mark(Icons.autorenew),
          l10n.contributionsRecurring,
          '',
          null,
        ),
      },
      NeedKind.savings => switch (overview?.goals
          .where((goal) => goal.goalId == item.itemId)
          .firstOrNull) {
        final goal? when goal.isProject => (
          const _Mark(Icons.flag_outlined),
          goal.name ?? l10n.projectTitle,
          l10n.contributionsSetAside,
          () => openForm(context, ProjectRoute(id: goal.goalId)),
        ),
        final _? => (
          const _Mark(Icons.savings_outlined),
          l10n.savingsGoalTitle,
          l10n.contributionsSetAside,
          () => openForm(context, const SavingsGoalRoute()),
        ),
        null => (
          const _Mark(Icons.savings_outlined),
          l10n.savingsGoalTitle,
          '',
          null,
        ),
      },
    };
    return ActionTile(
      leading: leading,
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Text(
        context.money(item.amount),
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      onTap: open,
    );
  }
}

/// A round icon, of the size of the badge of a category.
class _Mark extends StatelessWidget {
  const new(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: scheme.surfaceContainerHighest,
      foregroundColor: scheme.onSurfaceVariant,
      child: Icon(icon, size: 20),
    );
  }
}
