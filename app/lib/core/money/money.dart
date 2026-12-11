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

  /// The euro, the only currency used in V1.
  static const eur = Currency._('EUR', 2);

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
