import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/files/domain/entities/written_values.dart';

void main() {
  group('a day', () {
    int? read(String cell, {bool isMonthFirst = false}) {
      final day = readDay(cell);
      return day == null ? null : calendarDay(day, isMonthFirst: isMonthFirst);
    }

    test('is read as banks write it', () {
      for (final cell in [
        '14/12/2026',
        '14/12/26',
        '14.12.2026',
        '14-12-2026',
        '14 12 2026',
        '2026-12-14',
        '2026/12/14',
        '20261214',
        '14/12/2026 18:42:11',
        '2026-12-14 04:10:09',
        '2026-12-14T04:10:09Z',
        '14 Dec 2026',
        '14 déc. 2026',
        '14-DEC-26',
        '14.12.2026.',
        '2026.12.14.',
        '14/12/2026 à 18h42',
        '2026-12-14 04:10:09 +0000',
      ]) {
        expect(read(cell), 20261214, reason: cell);
      }
      expect(read('1er juin 2026'), 20260601);
      expect(read('3 juin 2026'), 20260603);
      expect(read('3 juil. 2026'), 20260703);
      expect(read('3 août 2026'), 20260803);
      expect(read('3 February 2026'), 20260203);
      expect(dateOf(20261214), DateTime(2026, 12, 14));
    });

    test('may have its month first', () {
      expect(read('12/14/2026'), isNull);
      expect(read('12/14/2026', isMonthFirst: true), 20261214);
      expect(read('2026-12-14', isMonthFirst: true), 20261214);
    });

    test('is nothing else', () {
      for (final cell in [
        '',
        'Date',
        '45,67',
        '14/12',
        '14/12-2026',
        '31/13/2026',
        '32/12/2026',
        '30/02/2026',
        '00/12/2026',
        '2026-13-01',
        '14 Foo 2026',
        '30 Feb 2026',
        '12345678',
        '1234567890',
        '19991301',
        'le 14/12/2026',
        '01.12.2026 - 15.12.2026',
        '2026-12-01 2026-12-15',
        '14/12/2026 CARREFOUR',
      ]) {
        expect(read(cell), isNull, reason: cell);
      }
    });
  });

  group('an amount', () {
    test('is read as banks write it', () {
      const cells = {
        '1 234,56 €': 123456,
        '1\u202f234,56': 123456,
        '1234.56': 123456,
        '-1,234.56': -123456,
        '1.234,56-': -123456,
        "1'234.50": 123450,
        '1.234.567,89': 123456789,
        '(12.50)': -1250,
        '+1850,00': 185000,
        '−45,67': -4567,
        '- 45,67 EUR': -4567,
        'EUR 45.67': 4567,
        '12,5': 1250,
        '45': 4500,
        '1,234': 123400,
        '45.678': 4567800,
        '0,800': 80,
        ',50': 50,
        '45.6700': 4567,
        '0,00': 0,
      };
      for (final MapEntry(key: cell, value: cents) in cells.entries) {
        expect(readAmount(cell), cents, reason: cell);
      }
      expect(readAmount('1234', decimals: 0), 1234);
      expect(readAmount('1234.00', decimals: 0), 1234);
    });

    test('is nothing else', () {
      for (final cell in [
        '',
        '-',
        '€',
        'CB 1234',
        '14/12/2026',
        '13.12.26',
        '1,234,56',
        '1.234.56',
        '45.6789',
        '12345678901234567890',
        'EUROPE 12,50',
        '1234567890123456789012345678901234567890',
      ]) {
        expect(readAmount(cell), isNull, reason: cell);
      }
    });

    test('is precise with its decimals only', () {
      expect(isPreciseAmount('45,67'), isTrue);
      expect(isPreciseAmount('-12.5 €'), isTrue);
      expect(isPreciseAmount('45'), isFalse);
      expect(isPreciseAmount('1,234'), isFalse);
      expect(isPreciseAmount('CB 12.50'), isFalse);
    });
  });
}
