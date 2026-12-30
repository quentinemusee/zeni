import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/phone_bars.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/label_group.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/quick_sort_controller.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Sorts what the app could not, a card at a time: one tap on a suggestion
/// sorts every transaction that reads the same, and teaches the app.
class QuickSortPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.month, super.key});

  /// The budget month to sort; null for everything.
  final BudgetMonth? month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final provider = quickSortProvider(month: month);
    final sort = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    final card = sort.card;
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(l10n.sortTitle),
        actions: [
          if (sort.total > 0)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 20),
              child: Center(
                child: Text(l10n.sortProgress(sort.done, sort.total)),
              ),
            ),
        ],
        bottom: sort.total == 0
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(value: sort.done / sort.total),
              ),
      ),
      body: !sort.ready
          ? const Center(child: CircularProgressIndicator())
          : card == null
          ? _End(sort: sort)
          : _SortCard(
              key: ValueKey(card.latest.id),
              group: card,
              notifier: notifier,
            ),
      bottomNavigationBar: switch (sort.last) {
        final decision? => _Undo(decision: decision, onUndo: notifier.undo),
        null => null,
      },
    );
  }
}

/// A group of transactions to sort and its likeliest categories.
class _SortCard extends ConsumerWidget {
  const new({required this.group, required this.notifier, super.key});

  final LabelGroup group;
  final QuickSort notifier;

  void _sort(String categoryId) {
    unawaited(HapticFeedback.lightImpact());
    notifier.sort(group, categoryId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesByIdProvider);
    final suggestions = [
      for (final id in notifier.suggestionsFor(group)) ?categories[id],
    ];
    final first = suggestions.firstOrNull;
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, shown, child) => IgnorePointer(
        // Nobody has read this card yet: the tap is the second of two on the
        // one before.
        ignoring: shown < 1,
        child: Opacity(
          opacity: still ? 1 : shown,
          child: Transform.translate(
            offset: Offset(0, still ? 0 : 24 * (1 - shown)),
            child: child,
          ),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          16,
          16,
          16,
          24,
        ).aboveNavigationBar(context),
        children: [
          Dismissible(
            key: ValueKey(group.latest.id),
            direction: first == null
                ? DismissDirection.endToStart
                : DismissDirection.horizontal,
            background: _SwipeHint(
              icon: categoryIcon(first),
              label: first == null ? '' : categoryName(l10n, first),
              color: theme.colorScheme.primaryContainer,
              onColor: theme.colorScheme.onPrimaryContainer,
              alignment: AlignmentDirectional.centerStart,
            ),
            secondaryBackground: _SwipeHint(
              icon: Icons.schedule,
              label: l10n.sortLater,
              color: theme.colorScheme.surfaceContainerHighest,
              onColor: theme.colorScheme.onSurfaceVariant,
              alignment: AlignmentDirectional.centerEnd,
            ),
            onDismissed: (direction) =>
                direction == DismissDirection.startToEnd && first != null
                ? _sort(first.id)
                : notifier.later(group),
            child: _GroupCard(group: group),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.sortQuestion,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          _Suggestions(
            categories: suggestions,
            onChosen: (category) => _sort(category.id),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.search),
            label: Text(l10n.sortOther),
            onPressed: () async {
              final id = await pickCategory(context, group.latest.spaceId);
              if (id != null && context.mounted) _sort(id);
            },
          ),
          TextButton(
            onPressed: () => notifier.later(group),
            child: Text(l10n.sortLater),
          ),
        ],
      ),
    );
  }
}

/// What a card holds: who, how much, when and where.
class _GroupCard extends ConsumerWidget {
  const new({required this.group});

  final LabelGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final latest = group.latest;
    final account = ref.watch(accountsByIdProvider)[latest.accountId];
    final date = l10n
        .formatDay(latest.bookedAt, ref.watch(clockProvider))
        .capitalized;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              latest.title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                context.money(latest.amount, signed: true),
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: group.isIncoming ? context.zeniColors.income : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [date, ?account?.shownName].join(' · '),
              style: muted,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              latest.bankLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (group.count > 1) ...[
              const SizedBox(height: 16),
              Center(
                child: Chip(
                  avatar: const Icon(Icons.layers_outlined),
                  label: Text(
                    '${l10n.sortSame(group.count)} · '
                    '${context.money(group.total)}',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The likeliest categories as big buttons.
class _Suggestions extends StatelessWidget {
  const new({required this.categories, required this.onChosen});

  final List<Category> categories;
  final ValueChanged<Category> onChosen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = constraints.maxWidth / scale < 300 ? 1 : 2;
        const gap = 8.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final category in categories)
              SizedBox(
                width: width,
                child: Card(
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    onTap: () => onChosen(category),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          CategoryAvatar(category: category),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              categoryName(l10n, category),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What a swipe does, seen behind the card.
class _SwipeHint extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.color,
    required this.onColor,
    required this.alignment,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color onColor;
  final AlignmentDirectional alignment;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(24),
    ),
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: 28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: onColor, size: 32),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(color: onColor)),
      ],
    ),
  );
}

/// The last decision, and the way back.
class _Undo extends ConsumerWidget {
  const new({required this.decision, required this.onUndo});

  final SortDecision decision;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final category = ref.watch(categoriesByIdProvider)[decision.categoryId];
    return PhoneBars(
      behindButtons: scheme.inverseSurface,
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: scheme.inverseSurface,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.sortSorted(
                        decision.group.latest.title,
                        category == null ? '' : categoryName(l10n, category),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onInverseSurface),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.inversePrimary,
                    ),
                    onPressed: onUndo,
                    child: Text(l10n.undo),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The end: everything is sorted, or what is left.
class _End extends StatelessWidget {
  const new({required this.sort});

  final QuickSortState sort;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (icon, title, text) = switch (sort) {
      QuickSortState(total: 0) => (
        Icons.check_circle_outline,
        l10n.sortNothing,
        null,
      ),
      QuickSortState(later: 0, :final sorted) => (
        Icons.celebration_outlined,
        l10n.sortDone,
        l10n.sortDoneBody(sorted),
      ),
      QuickSortState(sorted: 0, :final later) => (
        Icons.schedule,
        l10n.sortLeft(later),
        null,
      ),
      QuickSortState(:final later) => (
        Icons.thumb_up_outlined,
        l10n.sortPartDone,
        l10n.sortLeft(later),
      ),
    };
    return Center(
      child: SingleChildScrollView(
        child: EmptyState(
          icon: icon,
          title: title,
          text: text,
          action: l10n.sortFinish,
          onAction: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}
