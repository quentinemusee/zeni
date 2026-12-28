import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// A day as a file writes it: which number is the month may take the other
/// days of the file to tell.
typedef WrittenDay = ({int first, int second, int year, bool isYearFirst});

final _digit = RegExp('[0-9]');

// Only a time may follow a day: a period starts with a day too.
final _dayMonthYear = RegExp(
  r'^(\d{1,2})([/.\- ])(\d{1,2})\2(\d{4}|\d{2})\.?'
  r'(?:[ T,]\D{0,3}\d{1,2}[:h]\d\d.*)?$',
);
final _yearMonthDay = RegExp(
  r'^(\d{4})([/.\-])(\d{1,2})\2(\d{1,2})\.?'
  r'(?:[ T]\D{0,3}\d{1,2}[:h.]\d\d.*)?$',
);
final _compactDay = RegExp(r'^((?:19|20)\d\d)(\d\d)(\d\d)$');
final _dayMonthName = RegExp(
  r'^(\d{1,2})(?:er)?[ \-]([a-zà-ÿ]{3,9})\.?[ \-](\d{4}|\d{2})$',
  caseSensitive: false,
);

/// How the names of the months start, in French and in English.
const _months = [
  ['jan'], ['fev', 'feb'], ['mar'], ['avr', 'apr'], ['mai', 'may'], //
  ['juin', 'jun'], ['juil', 'jul'], ['aou', 'aug'], ['sep'], ['oct'], //
  ['nov'], ['dec'],
];

/// The day written in [cell], a time after it or not; `null` when [cell] is
/// something else.
WrittenDay? readDay(String cell) {
  if (!cell.startsWith(_digit)) return null;
  if (_dayMonthYear.firstMatch(cell) case final match?) {
    final day = (
      first: int.parse(match[1]!),
      second: int.parse(match[3]!),
      year: _yearOf(match[4]!),
      isYearFirst: false,
    );
    return calendarDay(day) == null &&
            calendarDay(day, isMonthFirst: true) == null
        ? null
        : day;
  }
  if (_dayMonthName.firstMatch(cell) case final match?) {
    final name = foldText(match[2]!);
    final month = _months.indexWhere((starts) => starts.any(name.startsWith));
    final day = (
      first: month + 1,
      second: int.parse(match[1]!),
      year: _yearOf(match[3]!),
      isYearFirst: true,
    );
    return calendarDay(day) == null ? null : day;
  }
  final match = _yearMonthDay.firstMatch(cell);
  final parts = match != null
      ? [match[1]!, match[3]!, match[4]!]
      : _compactDay.firstMatch(cell)?.groups([1, 2, 3]).nonNulls.toList();
  if (parts == null) return null;
  final day = (
    first: int.parse(parts[1]),
    second: int.parse(parts[2]),
    year: int.parse(parts[0]),
    isYearFirst: true,
  );
  return calendarDay(day) == null ? null : day;
}

final _part = RegExp(r'^(\d{1,3}) (?:sur|of) \d{1,3}$');

/// Which part of an operation a row is, from the `2 sur 3` or the `2 of 3` of
/// the exports of Zeni; `null` when [cell] is something else.
int? readPart(String cell) {
  final match = _part.firstMatch(cell);
  return match == null ? null : int.parse(match[1]!);
}

int _yearOf(String digits) =>
    int.parse(digits) + (digits.length == 2 ? 2000 : 0);

/// [day] as a number that grows with the days, `20261214`; `null` when the
/// calendar has no such day.
int? calendarDay(WrittenDay day, {bool isMonthFirst = false}) {
  final (month, dayOfMonth) = day.isYearFirst || isMonthFirst
      ? (day.first, day.second)
      : (day.second, day.first);
  return month >= 1 &&
          month <= 12 &&
          dayOfMonth >= 1 &&
          dayOfMonth <= DateTime.utc(day.year, month + 1, 0).day
      ? (day.year * 100 + month) * 100 + dayOfMonth
      : null;
}

/// The date of a [calendarDay].
DateTime dateOf(int calendarDay) =>
    DateTime(calendarDay ~/ 10000, calendarDay ~/ 100 % 100, calendarDay % 100);

/// What stands around an amount: its currency, and what may separate its
/// thousands besides a point or a comma.
final _around = RegExp(
  r"[\s'’€$£¤+]|"
  '(?<![a-z])'
  '(?:EUROS?|EUR|USD|GBP|CHF|CAD|AUD|JPY|SEK|NOK|DKK|PLN|CZK|HUF|RON|BGN|TRY|'
  'MAD|TND|DZD|XOF|XAF|XPF)'
  '(?![a-z])',
  caseSensitive: false,
);

/// A sign, a whole part, maybe in groups of three digits, and decimals.
final _amount = RegExp(
  '^([-−–(])?'
  r'([1-9]\d{0,2}([.,])\d{3}(?:\3\d{3})*|\d+)?'
  r'(?:([.,])(\d+))?'
  r'([-−–)])?$',
);
final _thousands = RegExp('[.,]');

/// Longer cells are texts.
const _longestAmount = 30;
final _notZero = RegExp('[1-9]');

/// The amount written in [cell], in minor units of a currency that has
/// [decimals] of them; `null` when [cell] is something else.
///
/// Knows `1 234,56 €`, `-1,234.56`, `1.234,56-`, `(12.50)` and `1'234.50`. A
/// point or a comma alone before three digits separates thousands, unless
/// there is none.
int? readAmount(String cell, {int decimals = 2}) {
  if (cell.length > _longestAmount) return null;
  final match = _amount.firstMatch(cell.replaceAll(_around, ''));
  if (match == null) return null;
  final fraction = (match[5] ?? '').padRight(decimals, '0');
  final digits =
      '${(match[2] ?? '').replaceAll(_thousands, '')}'
      '${fraction.substring(0, decimals)}';
  if (match[2] == null && match[5] == null ||
      match[3] != null && match[3] == match[4] ||
      fraction.contains(_notZero, decimals) ||
      digits.length > 15) {
    return null;
  }
  final cents = int.tryParse(digits) ?? 0;
  return match[1] == null && match[6] == null ? cents : -cents;
}

final _decimals = RegExp(r'[.,]\d\d?\D*$');

/// Whether [cell] is an amount with decimals: a number without them may be
/// anything else.
bool isPreciseAmount(String cell) =>
    _decimals.hasMatch(cell) && readAmount(cell) != null;
