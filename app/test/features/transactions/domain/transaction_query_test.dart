import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_query.dart';

/// Wednesday.
final today = DateTime(2026, 12, 16, 10, 30);

AccountTransaction transaction(
  int cents, [
  DateTime? bookedAt,
  Currency currency = Currency.eur,
]) => AccountTransaction(
  id: 't',
  accountId: 'a',
  spaceId: 's',
  bookedAt: bookedAt ?? DateTime(2026, 12, 5),
  amount: Money(cents, currency),
  rawLabel: '',
  normalizedLabel: '',
);

TransactionQuery parse(String text) =>
    TransactionQuery.parse(text, today: today);

/// `12,50 → 1250..1250`.
(int?, int?) amounts(String text) {
  final part = parse(text).parts.single as AmountPart;
  return (part.minCents, part.maxCents);
}

(DateTime?, DateTime?) days(String text) {
  final part = parse(text).parts.single as DatePart;
  return (part.from, part.to);
}

void main() {
  group('TransactionQuery', () {
    test('looks for words, without accents nor linking words', () {
      final query = parse('Café de la Gare');
      expect(query.words, ['cafe', 'gare']);
      expect(query.parts, isEmpty);
      expect(query.matches(transaction(-500), 'cb cafe de la gare'), isTrue);
      expect(query.matches(transaction(-500), 'cb cafe des arts'), isFalse);
      expect(parse('  ').isEmpty, isTrue);
      expect(parse('  ').matches(transaction(-500), ''), isTrue);
      expect(parse('la').words, ['la']);
    });

    test('understands amounts', () {
      expect(amounts('> 50'), (5000, null));
      expect(amounts('>50€'), (5000, null));
      expect(amounts('>= 50,5'), (5050, null));
      expect(amounts('plus de 1 234,56 €'), (123456, null));
      expect(amounts('au moins 10'), (1000, null));
      expect(amounts('supérieur à 10'), (1000, null));
      expect(amounts('more than 10'), (1000, null));
      expect(amounts('at least 10'), (1000, null));
      expect(amounts('over 10'), (1000, null));
      expect(amounts('< 20'), (null, 2000));
      expect(amounts('<=20'), (null, 2000));
      expect(amounts('moins de 20 euros'), (null, 2000));
      expect(amounts('au plus 20'), (null, 2000));
      expect(amounts('inférieur à 20'), (null, 2000));
      expect(amounts('less than 20'), (null, 2000));
      expect(amounts('under 20'), (null, 2000));
      expect(amounts('at most 20'), (null, 2000));
      expect(amounts('entre 10 et 20 €'), (1000, 2000));
      expect(amounts('between 20 and 10'), (1000, 2000));
      expect(amounts('12,50'), (1250, 1250));
      expect(amounts('12.5'), (1250, 1250));
      expect(amounts('50 €'), (5000, 5000));
      expect(amounts('50eur'), (5000, 5000));
      expect(amounts('1 000 000 €'), (100000000, 100000000));
    });

    test('looks for an amount in the currency it was typed with', () {
      Currency? typed(String text) =>
          (parse(text).parts.single as AmountPart).currency;
      bool finds(String text, int cents, String code) =>
          parse(text)
              .matches(transaction(cents, null, Currency.fromCode(code)), '');
      expect(typed('100,00'), isNull);
      expect(typed('> 100'), isNull);
      expect(typed('100 €'), Currency.eur);
      expect(typed('100 euros'), Currency.eur);
      expect(typed('100chf'), Currency('CHF'));
      expect(typed(r'100 $'), Currency('USD'));
      expect(typed('1 000 £'), Currency('GBP'));
      expect(typed('entre 10 et 20 CHF'), Currency('CHF'));
      expect(typed('entre 10 € et 20'), Currency.eur);
      // No amount is between euros and francs.
      expect(
        [
          for (final part in parse('entre 10 € et 20 CHF').parts)
            (part as AmountPart).currency,
        ],
        [Currency.eur, Currency('CHF')],
      );

      for (final code in ['EUR', 'CHF']) {
        expect(finds('100,00', -10000, code), isTrue, reason: code);
        expect(finds('> 50', -10000, code), isTrue, reason: code);
      }
      expect(finds('100 €', -10000, 'EUR'), isTrue);
      expect(finds('100 €', -10000, 'CHF'), isFalse);
      expect(finds('> 50 CHF', -10000, 'EUR'), isFalse);
      expect(finds('> 50 CHF', -10000, 'CHF'), isTrue);
      // A yen has no hundredths.
      expect(finds('100 ¥', -100, 'JPY'), isTrue);
      expect(finds('100', -100, 'JPY'), isTrue);
      expect(finds('100,00', -10000, 'JPY'), isFalse);
    });

    test('leaves unfinished amounts to the text', () {
      for (final text in [
        '>',
        '> café',
        'moins de',
        'entre 10',
        'entre dix',
        'entre 10 et',
        '1234 567',
        '10 "200"',
      ]) {
        expect(parse(text).parts, isEmpty, reason: text);
      }
    });

    test('takes a bare number for an amount or a text', () {
      final query = parse('42');
      expect(query.parts, isEmpty);
      expect(query.matches(transaction(-4299), 'cb lidl'), isTrue);
      expect(query.matches(transaction(-500), 'studio 42'), isTrue);
      expect(query.matches(transaction(-500), 'cb lidl'), isFalse);
    });

    test('understands days', () {
      final day16 = DateTime(2026, 12, 16);
      final day15 = DateTime(2026, 12, 15);
      expect(days("aujourd'hui"), (day16, day16));
      expect(days('aujourd’hui'), (day16, day16));
      expect(days('today'), (day16, day16));
      expect(days('hier'), (day15, day15));
      expect(days('yesterday'), (day15, day15));
      final week = (DateTime(2026, 12, 14), DateTime(2026, 12, 20));
      expect(days('cette semaine'), week);
      expect(days('this week'), week);
      final lastWeek = (DateTime(2026, 12, 7), DateTime(2026, 12, 13));
      expect(days('semaine dernière'), lastWeek);
      expect(days('la semaine dernière'), lastWeek);
      expect(days('last week'), lastWeek);
      final month = (DateTime(2026, 12), DateTime(2026, 12, 31));
      expect(days('ce mois'), month);
      expect(days('ce mois-ci'), month);
      expect(days('this month'), month);
      final lastMonth = (DateTime(2026, 11), DateTime(2026, 11, 30));
      expect(days('mois dernier'), lastMonth);
      expect(days('le mois dernier'), lastMonth);
      expect(days('last month'), lastMonth);
      final year = (DateTime(2026), DateTime(2026, 12, 31));
      expect(days('cette année'), year);
      expect(days('this year'), year);
      expect(days('2026'), year);
      final lastYear = (DateTime(2025), DateTime(2025, 12, 31));
      expect(days('année dernière'), lastYear);
      expect(days("l'année dernière"), lastYear);
      expect(days('last year'), lastYear);
    });

    test('takes a month for the latest one', () {
      expect(days('novembre'), (DateTime(2026, 11), DateTime(2026, 11, 30)));
      expect(days('en nov.'), (DateTime(2026, 11), DateTime(2026, 11, 30)));
      expect(days('Décembre'), (DateTime(2026, 12), DateTime(2026, 12, 31)));
      expect(days('février 2025'), (DateTime(2025, 2), DateTime(2025, 2, 28)));
      expect(
        TransactionQuery.parse('novembre', today: DateTime(2026, 3, 2)).parts,
        [isA<DatePart>().having((p) => p.from, 'from', DateTime(2025, 11))],
      );
    });

    test('understands a day of a month', () {
      final day = DateTime(2026, 11, 12);
      expect(days('12 novembre'), (day, day));
      expect(days('12/11'), (day, day));
      expect(days('12/11/26'), (day, day));
      expect(days('12/11/2026'), (day, day));
      expect(days('1er mars 2025'), (DateTime(2025, 3), DateTime(2025, 3)));
      // Not yet this year.
      expect(days('24 décembre'), (
        DateTime(2025, 12, 24),
        DateTime(2025, 12, 24),
      ));
      expect(parse('31 novembre').parts, [isA<DatePart>()]);
      expect(parse('31 novembre').words, ['31']);
      expect(parse('12/13').parts, isEmpty);
    });

    test('understands open periods', () {
      expect(days('depuis novembre'), (DateTime(2026, 11), null));
      expect(days('since 2025'), (DateTime(2025), null));
      expect(days('avant novembre'), (null, DateTime(2026, 10, 31)));
      expect(days('before 2025'), (null, DateTime(2024, 12, 31)));
      expect(parse('depuis Paris').words, ['depuis', 'paris']);
    });

    test('understands directions', () {
      expect(parse('revenus').matches(transaction(5000), ''), isTrue);
      expect(parse('income').matches(transaction(-5000), ''), isFalse);
      expect(parse('dépenses').matches(transaction(-5000), ''), isTrue);
      expect(parse('expenses').matches(transaction(5000), ''), isFalse);
    });

    test('combines the parts and the words', () {
      final query = parse('carrefour novembre > 50 €');
      expect(query.words, ['carrefour']);
      expect(query.parts, hasLength(2));
      final november = DateTime(2026, 11, 7);
      const label = 'cb carrefour';
      expect(query.matches(transaction(-6000, november), label), isTrue);
      expect(query.matches(transaction(-4000, november), label), isFalse);
      expect(query.matches(transaction(-6000), label), isFalse);
      expect(query.matches(transaction(-6000, november), 'cb lidl'), isFalse);
      expect(
        parse('avant novembre').matches(transaction(-1, november), ''),
        isFalse,
      );
      expect(
        parse('depuis novembre').matches(transaction(-1, november), ''),
        isTrue,
      );
      expect(parse('< 5').matches(transaction(-600), ''), isFalse);
    });

    test('drops a part the user does not want', () {
      final query = parse('carrefour novembre > 50 €');
      expect(query.without(query.parts.first), 'carrefour > 50 €');
      expect(query.without(query.parts.last), 'carrefour novembre');
    });

    test('finds a title that reads as something else', () {
      expect(TransactionQuery.exactly('Lidl', today: today), 'Lidl');
      final april = TransactionQuery.exactly('Avril "Bio"', today: today);
      expect(april, '"Avril  Bio "');
      expect(parse(april).parts, isEmpty);
    });

    test('only looks for quoted texts', () {
      final query = parse('"mars" "50 €" ""');
      expect(query.words, ['mars', '50 €']);
      expect(query.parts, isEmpty);
      expect(parse('"mai').words, ['mai']);
      expect(parse('12 "mars"').words, ['12', 'mars']);
      expect(parse('"la"').words, ['la']);
    });
  });
}
