import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/month_bars.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/months_story.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/budgets/presentation/months_providers.dart';
import 'package:zeni/features/files/presentation/imports_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The icon of the months side by side.
const IconData monthsIcon = Icons.insights_outlined;

/// Tells where a figure goes: « Ces trois derniers mois : 140 € de plus par
/// mois qu'il y a un an ».
String _trendText(AppLocalizations l10n, MonthsTrend trend, String amount) =>
    switch ((trend.base, trend.difference)) {
      (TrendBase.yearAgo, 0) => l10n.monthsTrendSameYear,
      (TrendBase.yearAgo, > 0) => l10n.monthsTrendMoreYear(amount),
      (TrendBase.yearAgo, _) => l10n.monthsTrendLessYear(amount),
      (TrendBase.monthsBefore, 0) => l10n.monthsTrendSameBefore,
      (TrendBase.monthsBefore, > 0) => l10n.monthsTrendMoreBefore(amount),
      (TrendBase.monthsBefore, _) => l10n.monthsTrendLessBefore(amount),
    };

/// Which account keeps the months from being compared, and since when it is
/// known; `null` when none does.
String? _waitsText(BuildContext context, WidgetRef ref, MonthsStory story) {
  final account = _accountOf(ref, story.waitsFor);
  final since = story.knownSince;
  if (account == null || since == null) return null;
  final l10n = context.l10n;
  return l10n.monthsWaitFor(
    account.name,
    l10n.formatMonth(since.key, ref.watch(clockProvider)),
  );
}

/// The account called [id], when this phone has it.
Account? _accountOf(WidgetRef ref, String? id) => ref
    .watch(accountsProvider)
    .value
    ?.where((account) => account.id == id)
    .firstOrNull;

/// What a month costs, on one line of the budgets: it opens the months side
/// by side. Nothing until enough months are known, unless an account added
/// since is the reason: the line then says so.
class MonthsTile extends ConsumerWidget {
  /// Creates the line.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final story = ref.watch(monthsStoryProvider);
    if (story == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    if (!story.isEnough) {
      final waits = _waitsText(context, ref, story);
      if (waits == null) return const SizedBox.shrink();
      return ListTile(
        leading: Icon(monthsIcon, color: context.zeniColors.jade),
        title: Text(l10n.monthsTitle),
        subtitle: Text(waits),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(openInTab(context, const MonthsRoute())),
      );
    }
    String money(int cents) => context.shortMoney(Money(cents, story.currency));
    final trend = story.trend(MonthsSubject.spent);
    return ListTile(
      leading: Icon(monthsIcon, color: context.zeniColors.jade),
      title: Text(l10n.monthsCost(money(story.usual(MonthsSubject.spent)))),
      subtitle: Text(
        trend == null
            ? l10n.monthsAverageOf(story.period.length)
            : _trendText(l10n, trend, money(trend.difference.abs())),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(openInTab(context, const MonthsRoute())),
    );
  }
}

/// The months side by side: what one costs, whether it goes up, and which
/// categories make it so. Each figure leads to the month or the category it
/// sums up.
class MonthsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<MonthsPage> createState() => _MonthsPageState();
}

class _MonthsPageState extends ConsumerState<MonthsPage> {
  MonthsSubject _subject = MonthsSubject.spent;

  /// The month whose figure shows under the bars; the last whole one until
  /// the user chooses.
  BudgetMonth? _chosen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final story = ref.watch(monthsStoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.monthsTitle)),
      body: RefreshPlaceholders(
        onRefresh: ref.read(budgetsControllerProvider.notifier).refreshMonths,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            16,
            0,
            16,
            32,
          ).aboveNavigationBar(context),
          children: [
            const CurrencySwitch(),
            if (story == null)
              const WaitingForSync()
            else if (!story.isEnough)
              _TooShort(story: story)
            else
              ..._content(context, story),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, MonthsStory story) {
    final l10n = context.l10n;
    final today = ref.watch(clockProvider);
    final currency = story.currency;
    String money(int cents) => context.shortMoney(Money(cents, currency));

    final whole = story.whole;
    final chosen = story.months.firstWhere(
      (figures) => figures.month == _chosen,
      orElse: () => whole.last,
    );
    final usual = story.usual(_subject);
    String nameOf(BudgetMonth month) => l10n.formatMonth(month.key, today);
    final amount = money(chosen.of(_subject));
    final barLabel = switch (_subject) {
      MonthsSubject.spent => l10n.transactionsMonthSpent,
      MonthsSubject.income => l10n.monthsBarIncome,
      MonthsSubject.saved => l10n.monthsBarSaved,
    };
    return [
      _Headline(story: story, subject: _subject),
      Card(
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (subject, label) in [
                (MonthsSubject.spent, l10n.monthSpent),
                (MonthsSubject.income, l10n.monthIncome),
                (MonthsSubject.saved, l10n.monthSaved),
              ])
                _SubjectFigure(
                  label: label,
                  amount: money(story.usual(subject)),
                  selected: subject == _subject,
                  onTap: () => setState(() => _subject = subject),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            MonthBars(
              level: usual,
              months: [
                for (final figures in story.months)
                  MonthBar(
                    label: l10n.formatShortMonth(figures.month.key),
                    value: figures.of(_subject),
                    selected: figures.month == chosen.month,
                    faded: !figures.whole,
                    semanticLabel: barLabel(
                      nameOf(figures.month),
                      money(figures.of(_subject)),
                    ),
                  ),
              ],
              onTap: (index) =>
                  setState(() => _chosen = story.months[index].month),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  // The level across the bars.
                  Container(
                    width: 14,
                    height: 1,
                    color: context.zeniColors.ink.withValues(alpha: 0.55),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.monthsAverageLevel(
                        story.period.length,
                        money(usual),
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              title: Text(
                chosen.month == story.months.last.month
                    ? l10n.monthsMonthGoingOn(
                        nameOf(chosen.month).capitalized,
                        amount,
                      )
                    : l10n.monthsMonthFigure(
                        nameOf(chosen.month).capitalized,
                        amount,
                      ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showBudgetMonth(context, ref, chosen.month),
            ),
          ],
        ),
      ),
      if (_subject == MonthsSubject.spent && story.changes.isNotEmpty) ...[
        SectionHeader(title: l10n.recapChanges),
        CategoryChanges(
          changes: story.changes,
          currency: currency,
          legend: story.base == TrendBase.yearAgo
              ? l10n.monthsNotchYear
              : l10n.monthsNotchBefore,
          detail: story.base == TrendBase.yearAgo
              ? l10n.monthsCategoryYear
              : l10n.monthsCategoryBefore,
        ),
      ],
      if (story.shares.isNotEmpty) ...[
        SectionHeader(title: l10n.monthsWhere),
        _Shares(story: story),
      ],
      if (story.isShort)
        if (story.knownSince case final since?) ...[
          const SizedBox(height: 28),
          _KnownSince(since: since),
        ],
    ];
  }
}

/// What a month is worth, in one sentence, then where it goes and what is
/// left of it.
class _Headline extends StatelessWidget {
  const new({required this.story, required this.subject});

  final MonthsStory story;
  final MonthsSubject subject;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.zeniColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    String money(int cents) =>
        context.shortMoney(Money(cents.abs(), story.currency));

    final usual = story.usual(subject);
    final headline = switch (subject) {
      MonthsSubject.spent => l10n.monthsCost(money(usual)),
      MonthsSubject.income => l10n.monthsIncome(money(usual)),
      MonthsSubject.saved when usual < 0 => l10n.monthsUnsaved(money(usual)),
      MonthsSubject.saved => l10n.monthsSaved(money(usual)),
    };
    // Spending more is the only rise to watch.
    final (rise, fall) = subject == MonthsSubject.spent
        ? (colors.amber, colors.jade)
        : (colors.jade, colors.amber);
    final trend = story.trend(subject);
    final left = story.left;
    final lines = [
      if (trend != null)
        (
          icon: switch (trend.difference) {
            0 => Icons.trending_flat,
            > 0 => Icons.trending_up,
            _ => Icons.trending_down,
          },
          color: switch (trend.difference) {
            0 => muted,
            > 0 => rise,
            _ => fall,
          },
          text: _trendText(l10n, trend, money(trend.difference)),
        ),
      if (left != null)
        if (left < 0)
          (
            icon: Icons.error_outline,
            color: colors.vermilion,
            text: l10n.monthsOverspent(money(left)),
          )
        else
          (
            icon: Icons.check_circle_outline,
            color: colors.jade,
            text: l10n.monthsLeft(
              money(left),
              story.monthsWithLeft,
              story.period.length,
            ),
          ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              headline,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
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

/// One of the three figures of a usual month: a tap makes it the subject of
/// the page.
class _SubjectFigure extends StatelessWidget {
  const new({
    required this.label,
    required this.amount,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String amount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? scheme.primaryContainer : null,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        amount,
                        maxLines: 1,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: selected ? scheme.onPrimaryContainer : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The main categories that weigh the most in a usual month; each leads to
/// what it is made of.
class _Shares extends ConsumerWidget {
  const new({required this.story});

  final MonthsStory story;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesByIdProvider);
    final heaviest = story.shares.first.cents;
    return Card(
      child: Column(
        children: [
          for (final share in story.shares)
            if (categories[share.categoryId] case final category?)
              _ShareTile(
                share: share,
                category: category,
                currency: story.currency,
                scale: heaviest,
              ),
        ],
      ),
    );
  }
}

class _ShareTile extends StatelessWidget {
  const new({
    required this.share,
    required this.category,
    required this.currency,
    required this.scale,
  });

  final CategoryShare share;
  final Category category;
  final Currency currency;

  /// What a whole bar is worth, in cents.
  final int scale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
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
                      Text(
                        l10n.percent(share.percent),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  PaceBar(
                    share: share.cents / scale,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.spendingAverage(
                      context.shortMoney(Money(share.cents, currency)),
                    ),
                    style: muted,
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

/// Since when the accounts are known, and the way to know more.
class _KnownSince extends ConsumerWidget {
  const new({required this.since});

  final BudgetMonth since;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final import = _importOf(context, ref);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.monthsKnownSince(
                l10n.formatMonth(since.key, ref.watch(clockProvider)),
              ),
              style: theme.textTheme.bodyLarge,
            ),
            if (import != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.monthsKnownSinceHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: import,
                child: Text(l10n.importTitle),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Starts the import of a file of the bank, when the space shown has one
/// current account of its own that can take it: with several, their own
/// pages offer it. With [only], that account and no other.
VoidCallback? _importOf(BuildContext context, WidgetRef ref, {String? only}) {
  final spaceId = ref.watch(currentSpaceProvider).value?.id;
  final accounts = [
    for (final account
        in ref.watch(accountsProvider).value ?? const <Account>[])
      if (account.spaceId == spaceId &&
          (only == null
              ? account.kind == AccountKind.checking
              : account.id == only) &&
          ref.watch(canImportProvider(account.id)))
        account,
  ];
  if (accounts.length != 1) return null;
  return () =>
      unawaited(openForm(context, ImportRoute(accountId: accounts.single.id)));
}

/// Too few whole months to tell what one costs.
class _TooShort extends ConsumerWidget {
  const new({required this.story});

  final MonthsStory story;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final waits = _waitsText(context, ref, story);
    final import = _importOf(
      context,
      ref,
      only: waits == null ? null : story.waitsFor,
    );
    return EmptyState(
      icon: monthsIcon,
      title: l10n.monthsEmptyTitle,
      text: switch (story.knownSince) {
        _ when waits != null => waits,
        final since? => l10n.monthsEmptySince(
          l10n.formatMonth(since.key, ref.watch(clockProvider)),
        ),
        null => l10n.monthsEmpty,
      },
      action: import == null ? null : l10n.importTitle,
      onAction: import,
    );
  }
}
