import 'package:meta/meta.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// What the widget of the home screen tells about a space.
///
/// Zeni may stay closed for days, and the widget computes nothing: there is
/// one page for each day left of the budget month, drawn from the last known
/// figures.
@immutable
final class WidgetMonth {
  /// Creates the pages of [space].
  const new({required this.space, required this.days, required this.overview});

  /// Works out the pages of [space] from [today] on; [today] must be in the
  /// month of [overview].
  factory build({
    required Space space,
    required BalanceHeader header,
    required BudgetOverview overview,
    required DateTime today,
  }) {
    final last = overview.endsOn;
    final end = DateTime.utc(last.year, last.month, last.day);
    final left = end.difference(
      DateTime.utc(today.year, today.month, today.day),
    );
    return WidgetMonth(
      space: space,
      overview: overview,
      days: [
        for (var i = 0; i <= left.inDays; i++)
          MonthTimeline.build(
            header: header,
            startsOn: overview.startsOn,
            endsOn: overview.endsOn,
            today: DateTime(today.year, today.month, today.day + i),
            spent: overview.spentIn(header.balance.currency),
            budget: overview.totalBudget?.available,
          ),
      ],
    );
  }

  /// The space.
  final Space space;

  /// The month, seen from each of its days left.
  final List<MonthTimeline> days;

  /// The budgets of the month.
  final BudgetOverview overview;
}
