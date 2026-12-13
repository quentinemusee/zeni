import 'package:zeni/features/provisions/domain/entities/due_date.dart';

/// How often a provision falls due.
enum ProvisionFrequency {
  /// Every month.
  monthly(1),

  /// Every two months.
  twoMonths(2),

  /// Every three months.
  quarterly(3),

  /// Every six months.
  halfYearly(6),

  /// Once a year.
  yearly(12);

  new(this.months);

  /// The months between two due dates.
  final int months;

  /// The due dates, every year, of this frequency from [anchor], in
  /// calendar order; a day past the end of a month becomes its last day
  /// (February 29 included).
  List<DueDate> dueDates(DueDate anchor) => [
    for (var i = 0; i < 12 ~/ months; i++)
      _clamped((anchor.month - 1 + i * months) % 12 + 1, anchor.day),
  ]..sort();

  static DueDate _clamped(int month, int day) {
    // Day 0 of the next month is the last day of this one; 2000 is a leap
    // year.
    final last = DateTime(2000, month + 1, 0).day;
    return DueDate(month, day < last ? day : last);
  }

  /// The frequency giving exactly [dates], if any.
  static ProvisionFrequency? of(List<DueDate> dates) {
    if (dates.isEmpty) return null;
    // The latest day was not shortened to fit its month.
    final anchor = dates.reduce((a, b) => b.day > a.day ? b : a);
    for (final frequency in values) {
      final expected = frequency.dueDates(anchor);
      final sorted = [...dates]..sort();
      if (expected.length == sorted.length &&
          [for (var i = 0; i < sorted.length; i++) expected[i] == sorted[i]]
              .every((same) => same)) {
        return frequency;
      }
    }
    return null;
  }
}
