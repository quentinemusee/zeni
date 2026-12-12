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

  group('Currency.fromCode', () {
    test('reuses the euro and knows zero-decimal currencies', () {
      expect(Currency.fromCode('EUR'), same(Currency.eur));
      expect(Currency.fromCode('JPY').decimalDigits, 0);
      expect(Currency.fromCode('USD').decimalDigits, 2);
    });
  });

  group('Money input', () {
    test('parses typed amounts', () {
      expect(Money.tryParse('1 234,56', Currency.eur), const Money.eur(123456));
      expect(Money.tryParse('-12.5', Currency.eur), const Money.eur(-1250));
      expect(Money.tryParse('+7', Currency.eur), const Money.eur(700));
      expect(Money.tryParse('3,', Currency.eur), const Money.eur(300));
      expect(
        Money.tryParse('1\u202f000', Currency.eur),
        const Money.eur(100000),
      );
      expect(
        Money.tryParse('1500', Currency.fromCode('JPY')),
        Money(1500, Currency.fromCode('JPY')),
      );
    });

    test('rejects what is not an amount', () {
      expect(Money.tryParse('', Currency.eur), isNull);
      expect(Money.tryParse('abc', Currency.eur), isNull);
      expect(Money.tryParse('1.005', Currency.eur), isNull);
      expect(Money.tryParse('1,2,3', Currency.eur), isNull);
      expect(Money.tryParse('99999999999999999', Currency.eur), isNull);
    });

    test('formats amounts for editing, round-trip', () {
      expect(const Money.eur(123456).toInputString(), '1234.56');
      expect(const Money.eur(-5).toInputString(decimalSeparator: ','), '-0,05');
      expect(const Money.eur(0).toInputString(), '0.00');
      expect(Money(1500, Currency.fromCode('JPY')).toInputString(), '1500');
      for (final cents in [0, 1, -1, 99, 100, -123456, 987654321]) {
        final money = Money.eur(cents);
        expect(Money.tryParse(money.toInputString(), Currency.eur), money);
      }
    });
  });
}
