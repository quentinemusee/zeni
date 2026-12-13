import 'package:meta/meta.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';

/// How many budget months a period spans.
enum PeriodSpan {
  /// One budget month.
  month(1),

  /// Two budget months.
  twoMonths(2),

  /// Three budget months.
  quarter(3),

  /// Six budget months.
  semester(6),

  /// Twelve budget months.
  year(12);

  new(this.months);

  /// The number of budget months.
  final int months;
}

/// Consecutive budget months, aligned on the calendar: quarters start in
/// January, April, July and October, semesters in January and July, years
/// in January, two-month periods in odd months.
@immutable
final class TransactionPeriod {
  /// The period of [span] holding [month], with budget months starting on
  /// [startDay].
  factory containing(
    BudgetMonth month,
    PeriodSpan span, {
    required int startDay,
  }) {
    final index = _index(month);
    return TransactionPeriod._(
      _month(index - index % span.months),
      span,
      startDay,
    );
  }

  const new _(this.first, this.span, this.startDay);

  /// The first budget month.
  final BudgetMonth first;

  /// The number of budget months.
  final PeriodSpan span;

  /// The day budget months start on.
  final int startDay;

  /// The last budget month.
  BudgetMonth get last => _month(_index(first) + span.months - 1);

  /// Whether [month] is in the period.
  bool contains(BudgetMonth month) {
    final index = _index(month);
    return index >= _index(first) && index <= _index(last);
  }

  /// Whether the transaction booked on [day] is in the period.
  bool containsDay(DateTime day) =>
      contains(BudgetMonth.containing(day, startDay: startDay));

  /// The period [count] periods later (earlier when negative).
  TransactionPeriod shifted(int count) => TransactionPeriod._(
    _month(_index(first) + count * span.months),
    span,
    startDay,
  );

  static int _index(BudgetMonth month) => month.year * 12 + month.month - 1;

  static BudgetMonth _month(int index) =>
      BudgetMonth(index ~/ 12, index % 12 + 1);

  @override
  bool operator ==(Object other) =>
      other is TransactionPeriod &&
      other.first == first &&
      other.span == span &&
      other.startDay == startDay;

  @override
  int get hashCode => Object.hash(first, span, startDay);

  @override
  String toString() => 'TransactionPeriod($first, $span, day $startDay)';
}
