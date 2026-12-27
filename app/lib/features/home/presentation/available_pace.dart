import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';

/// What the available amount of [timeline] allows until the end of the month,
/// with its amounts written by [write].
String availablePace(
  AppLocalizations l10n,
  MonthTimeline timeline, {
  required String Function(Money amount) write,
}) {
  final end = l10n.formatShortDate(timeline.days.last.date);
  return switch (timeline) {
    MonthTimeline(budgetSetsPace: true, perDay: Money(isZero: true)) =>
      l10n.ringBudgetSpent,
    MonthTimeline(perDay: Money(isZero: true)) => l10n.ringNothingLeft(end),
    MonthTimeline(daysLeft: 1) => l10n.ringLastDay,
    MonthTimeline(budgetSetsPace: true) => l10n.ringPerDayBudget(
      write(timeline.perDay),
    ),
    _ => l10n.ringPerDay(write(timeline.perDay), end),
  };
}
