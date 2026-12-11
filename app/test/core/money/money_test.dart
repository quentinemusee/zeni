import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';

void main() {
  group('Currency', () {
    test('accepts ISO codes', () {
      final usd = Currency('USD');
      expect(usd.code, 'USD');
      expect(usd.decimalDigits, 2);
      expect(usd.toString(), 'USD');
      expect(Currency('JPY', decimalDigits: 0).decimalDigits, 0);
    });

    test('rejects invalid codes and digits', () {
      expect(() => Currency('eur'), throwsArgumentError);
      expect(() => Currency('EURO'), throwsArgumentError);
      expect(() => Currency('EUR', decimalDigits: -1), throwsArgumentError);
    });

    test('compares by value', () {
      expect(Currency('EUR'), Currency.eur);
      expect(Currency('EUR').hashCode, Currency.eur.hashCode);
      expect(Currency('EUR', decimalDigits: 0), isNot(Currency.eur));
    });
  });

  group('Money', () {
    const a = Money.eur(1050);
    const b = Money.eur(250);

    test('exposes cents and currency', () {
      expect(a.cents, 1050);
      expect(a.currency, Currency.eur);
      expect(const Money.zero(Currency.eur).isZero, isTrue);
      expect(a.isZero, isFalse);
      expect(a.isNegative, isFalse);
      expect((-a).isNegative, isTrue);
    });

    test('builds amounts at runtime', () {
      // Tear-offs force non-const calls, which coverage counts.
      const eur = Money.eur;
      const zero = Money.zero;
      expect(eur(5).cents, 5);
      expect(zero(Currency.eur).isZero, isTrue);
    });

    test('adds, subtracts and negates', () {
      expect(a + b, const Money.eur(1300));
      expect(a - b, const Money.eur(800));
      expect(b - a, const Money.eur(-800));
      expect(-a, const Money.eur(-1050));
    });

    test('compares amounts', () {
      expect(a.compareTo(b), greaterThan(0));
      expect(b.compareTo(a), lessThan(0));
      expect(a.compareTo(const Money.eur(1050)), 0);
    });

    test('converts to major units for display', () {
      expect(a.majorUnits, 10.5);
      expect(Money(1234, Currency('JPY', decimalDigits: 0)).majorUnits, 1234);
    });

    test('refuses to mix currencies', () {
      final usd = Money(100, Currency('USD'));
      expect(() => a + usd, throwsArgumentError);
      expect(() => a - usd, throwsArgumentError);
      expect(() => a.compareTo(usd), throwsArgumentError);
    });

    test('has value semantics', () {
      expect(a, const Money(1050, Currency.eur));
      expect(a.hashCode, const Money.eur(1050).hashCode);
      expect(a, isNot(b));
      expect(a.toString(), '1050 EUR minor units');
    });
  });
}
