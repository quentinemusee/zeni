import 'package:meta/meta.dart';

/// An ISO 4217 currency.
@immutable
final class Currency {
  /// Creates a currency from its three-letter upper-case [code].
  new(this.code, {this.decimalDigits = 2}) {
    if (!_codePattern.hasMatch(code)) {
      throw ArgumentError.value(code, 'code', 'Not an ISO 4217 code');
    }
    if (decimalDigits < 0) {
      throw ArgumentError.value(decimalDigits, 'decimalDigits');
    }
  }

  const new _(this.code, this.decimalDigits);

  /// The currency for an ISO 4217 [code] read from the server.
  factory fromCode(String code) {
    if (code == eur.code) return eur;
    return Currency(
      code,
      decimalDigits: _zeroDecimalCodes.contains(code) ? 0 : 2,
    );
  }

  /// The euro, the only currency used in V1.
  static const eur = Currency._('EUR', 2);

  static const _zeroDecimalCodes = {'JPY', 'KRW', 'ISK'};

  static final _codePattern = RegExp(r'^[A-Z]{3}$');

  /// The ISO 4217 code, for example `EUR`.
  final String code;

  /// The number of minor-unit digits (2 for cents).
  final int decimalDigits;

  @override
  bool operator ==(Object other) =>
      other is Currency &&
      other.code == code &&
      other.decimalDigits == decimalDigits;

  @override
  int get hashCode => Object.hash(code, decimalDigits);

  @override
  String toString() => code;
}

/// An amount of money in integer minor units (cents), never a float.
@immutable
final class Money implements Comparable<Money> {
  /// Creates an amount of [cents] in [currency].
  const new(this.cents, this.currency);

  /// A zero amount in [currency].
  const new zero(this.currency) : cents = 0;

  /// Creates an amount of euro [cents].
  const new eur(this.cents) : currency = Currency.eur;

  static final _inputPattern = RegExp(r'^([+-]?)(\d+)(?:[.,](\d*))?$');
  static final _inputSpaces = RegExp('[\\s\u00a0\u202f]');

  /// Parses an amount typed by the user, such as `1 234,56`, `-12.5` or
  /// `1234`, in [currency]. Accepts a comma or a dot as decimal separator
  /// and spaces between digit groups. Returns `null` when [input] is not an
  /// amount, has too many decimals or is too large.
  static Money? tryParse(String input, Currency currency) {
    final match = _inputPattern.firstMatch(input.replaceAll(_inputSpaces, ''));
    if (match == null) return null;
    final fraction = match.group(3) ?? '';
    if (fraction.length > currency.decimalDigits) return null;
    final digits =
        '${match.group(2)}${fraction.padRight(currency.decimalDigits, '0')}';
    if (digits.length > 15) return null;
    final value = int.parse(digits);
    return Money(match.group(1) == '-' ? -value : value, currency);
  }

  /// The amount as a user would type it, without grouping, for example
  /// `-1234,56` with a comma [decimalSeparator]. Parsed back by [tryParse].
  String toInputString({String decimalSeparator = '.'}) {
    final digits = currency.decimalDigits;
    final magnitude = cents.abs().toString().padLeft(digits + 1, '0');
    final whole = magnitude.substring(0, magnitude.length - digits);
    final fraction = magnitude.substring(magnitude.length - digits);
    final sign = cents < 0 ? '-' : '';
    return digits == 0
        ? '$sign$whole'
        : '$sign$whole$decimalSeparator$fraction';
  }

  /// The amount in minor units; negative for outflows.
  final int cents;

  /// The currency of the amount.
  final Currency currency;

  /// Whether the amount is zero.
  bool get isZero => cents == 0;

  /// Whether the amount is strictly negative.
  bool get isNegative => cents < 0;

  /// The amount in major units, for display only.
  ///
  /// Never compute with it: use [cents].
  double get majorUnits {
    var divisor = 1;
    for (var i = 0; i < currency.decimalDigits; i++) {
      divisor *= 10;
    }
    return cents / divisor;
  }

  /// Adds [other], which must be in the same currency.
  Money operator +(Money other) {
    _checkSameCurrency(other);
    return Money(cents + other.cents, currency);
  }

  /// Subtracts [other], which must be in the same currency.
  Money operator -(Money other) {
    _checkSameCurrency(other);
    return Money(cents - other.cents, currency);
  }

  /// The opposite amount.
  Money operator -() => Money(-cents, currency);

  /// Compares amounts of the same currency.
  @override
  int compareTo(Money other) {
    _checkSameCurrency(other);
    return cents.compareTo(other.cents);
  }

  void _checkSameCurrency(Money other) {
    if (other.currency != currency) {
      throw ArgumentError(
        'Cannot combine $currency and ${other.currency} amounts',
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.cents == cents && other.currency == currency;

  @override
  int get hashCode => Object.hash(cents, currency);

  @override
  String toString() => '$cents ${currency.code} minor units';
}
