import 'package:meta/meta.dart';

/// A budget month, keyed by the calendar month it starts in.
///
/// With a start day of 25, the budget month of December 2026 runs from
/// 25 December to 24 January. The server computes the exact bounds
/// (`public.budget_month_bounds`); this type only names the months.
@immutable
final class BudgetMonth implements Comparable<BudgetMonth> {
  /// Creates the budget month starting in [month] (1 to 12) of [year].
  new(this.year, this.month) {
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month', 'Must be between 1 and 12');
    }
  }

  /// The budget month holding [day] when months start on [startDay]
  /// (clamped to the last day of short months), as `budget_month_of` does.
  factory containing(DateTime day, {required int startDay}) {
    final daysInMonth = DateTime(day.year, day.month + 1, 0).day;
    final start = startDay < daysInMonth ? startDay : daysInMonth;
    final calendar = BudgetMonth(day.year, day.month);
    return day.day >= start ? calendar : calendar.previous;
  }

  /// The year it starts in.
  final int year;

  /// The calendar month it starts in, 1 to 12.
  final int month;

  /// The first day of its calendar month: the key the server uses.
  DateTime get key => DateTime(year, month);

  /// The following budget month.
  BudgetMonth get next =>
      month == 12 ? BudgetMonth(year + 1, 1) : BudgetMonth(year, month + 1);

  /// The previous budget month.
  BudgetMonth get previous =>
      month == 1 ? BudgetMonth(year - 1, 12) : BudgetMonth(year, month - 1);

  /// How many months after [other] it is; negative when before.
  int monthsAfter(BudgetMonth other) =>
      (year - other.year) * 12 + month - other.month;

  @override
  int compareTo(BudgetMonth other) => monthsAfter(other);

  @override
  bool operator ==(Object other) =>
      other is BudgetMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => 'BudgetMonth($year-$month)';
}
