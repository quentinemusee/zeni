import 'package:meta/meta.dart';

/// A day of the year a provision falls due, every year.
@immutable
final class DueDate implements Comparable<DueDate> {
  /// Creates the due date of [day] of [month] (1 to 12).
  const new(this.month, this.day);

  /// The due date of [date], whatever its year.
  new of(DateTime date) : this(date.month, date.day);

  /// The month, 1 to 12.
  final int month;

  /// The day, 1 to 31; a day past the end of a short month is its last day.
  final int day;

  /// This due date in [year].
  DateTime inYear(int year) {
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > lastDay ? lastDay : day);
  }

  @override
  int compareTo(DueDate other) => month != other.month
      ? month.compareTo(other.month)
      : day.compareTo(other.day);

  @override
  bool operator ==(Object other) =>
      other is DueDate && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(month, day);

  @override
  String toString() => 'DueDate($month-$day)';
}
