import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/budgets/presentation/budget_labels.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';
import 'package:zeni/features/home/domain/entities/upcoming_item.dart';
import 'package:zeni/features/home/presentation/available_sheet.dart';
import 'package:zeni/features/home/presentation/month_ring.dart';
import 'package:zeni/features/home/presentation/upcoming.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

part 'month_section.g.dart';

/// Whether the user has already travelled through the month: the hint that
/// tells how goes away.
@Riverpod(keepAlive: true)
class RingTurned extends _$RingTurned {
  static const _key = 'ring_turned';

  @override
  bool build() {
    unawaited(_restore());
    // No hint that shows, then leaves.
    return true;
  }

  Future<void> _restore() async {
    if (!await ref.read(localFlagsProvider).read(_key)) state = false;
  }

  /// The knob was turned.
  void done() {
    if (state) return;
    state = true;
    unawaited(ref.read(localFlagsProvider).write(_key, value: true));
  }
}

/// The current month: what can still be spent inside the ring, and any day
/// of the month a turn of its knob away.
class MonthSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const new({required this.timeline, super.key});

  /// The month.
  final MonthTimeline timeline;

  @override
  ConsumerState<MonthSection> createState() => _MonthSectionState();
}

class _MonthSectionState extends ConsumerState<MonthSection> {
  /// The day looked at, `null` for today.
  int? _chosen;

  MonthTimeline get _timeline => widget.timeline;
  int get _index => _chosen ?? _timeline.todayIndex;

  @override
  void didUpdateWidget(MonthSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another space, month or day: back to today.
    final old = oldWidget.timeline;
    if (old.days.length != _timeline.days.length ||
        old.today.date != _timeline.today.date) {
      _chosen = null;
    }
  }

  void _show(int index) {
    ref.read(ringTurnedProvider.notifier).done();
    setState(() => _chosen = index == _timeline.todayIndex ? null : index);
  }

  String _describe(int index) {
    final l10n = context.l10n;
    final day = _timeline.days[index];
    final date = l10n.formatDay(day.date, _timeline.today.date);
    final spent = context.money(day.spent);
    return switch (day.balance) {
      final balance? => l10n.ringDayValue(date, context.money(balance), spent),
      null => l10n.ringDayValueSpent(date, spent),
    };
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final index = _index;
    final today = index == _timeline.todayIndex;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          MonthRing(
            days: _timeline.days.length,
            today: _timeline.todayIndex,
            index: index,
            dayOfMonth: (index) => '${_timeline.days[index].date.day}',
            shareOf: _timeline.spentShare,
            color: _timeline.status.color(context.zeniColors),
            onChanged: _show,
            semanticLabel: context.l10n.ringSemantics,
            semanticValueOf: _describe,
            child: today
                ? _Available(timeline: _timeline)
                : _DayFigures(timeline: _timeline, index: index),
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: still ? Duration.zero : const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: today
                ? _Pace(timeline: _timeline)
                : _DayOperations(
                    timeline: _timeline,
                    index: index,
                    onBack: () => _show(_timeline.todayIndex),
                  ),
          ),
        ],
      ),
    );
  }
}

/// What can still be spent; a tap tells how it is computed.
class _Available extends StatelessWidget {
  const new({required this.timeline});

  final MonthTimeline timeline;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final end = l10n.formatShortDate(timeline.days.last.date);
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => unawaited(showAvailable(context)),
      child: _Figures(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.headerAvailable,
              style: theme.textTheme.labelLarge?.copyWith(color: muted),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.info_outline,
              size: 16,
              color: muted,
              semanticLabel: l10n.availableDetails,
            ),
          ],
        ),
        amount: context.roundMoney(timeline.available),
        color: timeline.available.isNegative
            ? theme.colorScheme.error
            : theme.colorScheme.onSurface,
        details: switch (timeline) {
          MonthTimeline(budgetSetsPace: true, perDay: Money(isZero: true)) =>
            l10n.ringBudgetSpent,
          MonthTimeline(perDay: Money(isZero: true)) => l10n.ringNothingLeft(
            end,
          ),
          MonthTimeline(daysLeft: 1) => l10n.ringLastDay,
          MonthTimeline(budgetSetsPace: true) => l10n.ringPerDayBudget(
            context.roundMoney(timeline.perDay),
          ),
          _ => l10n.ringPerDay(context.roundMoney(timeline.perDay), end),
        },
      ),
    );
  }
}

/// What the balance was on a past day, or should be on a day to come.
class _DayFigures extends StatelessWidget {
  const new({required this.timeline, required this.index});

  final MonthTimeline timeline;
  final int index;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final day = timeline.days[index];
    final balance = day.balance;
    return _Figures(
      label: Text(
        l10n.formatDay(day.date, timeline.today.date).capitalized,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelLarge,
      ),
      amount: context.roundMoney(balance ?? day.spent),
      color: balance != null && balance.isNegative
          ? theme.colorScheme.error
          : theme.colorScheme.onSurface,
      details: balance == null
          ? l10n.monthSpent
          : index > timeline.todayIndex
          ? l10n.ringBalanceExpected
          : l10n.ringBalanceOn,
    );
  }
}

/// A figure and what it is, sized to hold inside the ring.
class _Figures extends StatelessWidget {
  const new({
    required this.label,
    required this.amount,
    required this.color,
    required this.details,
  });

  final Widget label;
  final String amount;
  final Color color;
  final String details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 190),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            label,
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                maxLines: 1,
                style: theme.textTheme.displayMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  height: 1.2,
                ),
              ),
            ),
            Text(
              details,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether the money goes as fast as the month.
class _Pace extends ConsumerWidget {
  const new({required this.timeline});

  final MonthTimeline timeline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final status = timeline.status;
    final turned = ref.watch(ringTurnedProvider);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              status.icon,
              size: 20,
              color: status.color(context.zeniColors),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                status.label(l10n),
                style: theme.textTheme.titleSmall,
              ),
            ),
          ],
        ),
        if (timeline.hasBudget)
          Text(
            l10n.ringSpentOf(
              context.roundMoney(timeline.today.spent),
              context.roundMoney(timeline.limit),
            ),
            style: muted,
            textAlign: TextAlign.center,
          )
        else
          TextButton(
            onPressed: () => unawaited(const BudgetRoute().push<void>(context)),
            child: Text(l10n.ringNoBudgetAction),
          ),
        if (!turned)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.touch_app_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(l10n.ringHint, style: muted)),
              ],
            ),
          ),
      ],
    );
  }
}

/// What moved on a past day, or what is due on a day to come.
class _DayOperations extends StatelessWidget {
  const new({
    required this.timeline,
    required this.index,
    required this.onBack,
  });

  final MonthTimeline timeline;
  final int index;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final day = timeline.days[index];
    final future = index > timeline.todayIndex;
    final before = index == 0 ? null : timeline.days[index - 1].spent;
    final spent = before == null ? day.spent : day.spent - before;
    final due = day.expected.fold(
      Money.zero(day.spent.currency),
      (sum, series) => sum + series.amount,
    );
    return Column(
      children: [
        Text(switch ((future, future ? due.isZero : spent.cents <= 0)) {
          (true, true) => l10n.ringNothingExpected,
          (true, false) => l10n.ringExpected(context.money(due, signed: true)),
          (false, true) => l10n.ringNothingThatDay,
          (false, false) => l10n.ringSpentThatDay(context.money(spent)),
        }, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (day.transactions.isNotEmpty || day.expected.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (final transaction in day.transactions)
                  TransactionTile(
                    key: ValueKey(transaction.id),
                    transaction: transaction,
                  ),
                for (final series in day.expected)
                  UpcomingTile(item: UpcomingSeries(series)),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: onBack,
          icon: const Icon(Icons.today_outlined),
          label: Text(l10n.ringBackToToday),
        ),
      ],
    );
  }
}
