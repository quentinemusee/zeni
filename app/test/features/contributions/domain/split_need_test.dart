import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/contributions/domain/usecases/split_need.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';

SpaceMember _member(String id, {int? income}) => SpaceMember(
  userId: id,
  displayName: id,
  isOwner: false,
  trustAll: false,
  joinedAt: DateTime(2026),
  income: income == null ? null : Money.eur(income),
);

Map<String, int>? _cents(Map<String, Money>? shares) =>
    shares?.map((userId, share) => MapEntry(userId, share.cents));

void main() {
  final couple = [_member('a'), _member('b')];

  // The same examples as in contributions.test.sql.
  group('splitNeed', () {
    test('follows the incomes', () {
      final members = [
        _member('a', income: 240000),
        _member('b', income: 160000),
      ];

      expect(_cents(splitByIncome(const Money.eur(100000), members)), {
        'a': 60000,
        'b': 40000,
      });
    });

    test('gives what is left to the largest remainders, in whole euros', () {
      final three = [...couple, _member('c')];

      expect(_cents(splitEqually(const Money.eur(100000), three)), {
        'a': 33400,
        'b': 33300,
        'c': 33300,
      });
      expect(_cents(splitEqually(const Money.eur(100100), couple)), {
        'a': 50100,
        'b': 50000,
      });
      expect(
        _cents(
          splitByIncome(const Money.eur(100000), [
            _member('a', income: 200000),
            _member('b', income: 100000),
          ]),
        ),
        {'a': 66700, 'b': 33300},
      );
    });

    test('goes down to the cent when the need does', () {
      expect(
        _cents(
          splitEqually(const Money.eur(100001), [...couple, _member('c')]),
        ),
        {'a': 33334, 'b': 33334, 'c': 33333},
      );
    });

    test('takes the largest amounts there are', () {
      const large = 900000000000000;

      expect(
        _cents(
          splitByIncome(const Money.eur(large), [
            _member('a', income: large),
            _member('b', income: large),
          ]),
        ),
        {'a': large ~/ 2, 'b': large ~/ 2},
      );
    });

    test('is nothing without an income, or when nobody earns any', () {
      const need = Money.eur(100000);

      expect(splitByIncome(need, [_member('a', income: 1), couple.last]), null);
      expect(
        splitByIncome(need, [_member('a', income: 0), _member('b', income: 0)]),
        null,
      );
      expect(splitByIncome(need, const []), null);
      expect(splitEqually(need, const []), isEmpty);
    });

    test('lets someone without any income pay nothing', () {
      expect(
        _cents(
          splitByIncome(const Money.eur(100000), [
            _member('a', income: 0),
            _member('b', income: 160000),
          ]),
        ),
        {'a': 0, 'b': 100000},
      );
    });
  });

  group('splitLike', () {
    test('keeps the proportions', () {
      expect(
        _cents(
          splitLike(const {
            'a': Money.eur(60000),
            'b': Money.eur(40000),
          }, need: const Money.eur(50000)),
        ),
        {'a': 30000, 'b': 20000},
      );
    });

    test('changes nothing when they already add up', () {
      const shares = {'a': Money.eur(50050), 'b': Money.eur(49950)};

      expect(splitLike(shares, need: const Money.eur(100000)), same(shares));
    });

    test('is equal when nobody paid anything', () {
      const zero = Money.eur(0);

      expect(
        _cents(
          splitLike(const {'a': zero, 'b': zero}, need: const Money.eur(20000)),
        ),
        {'a': 10000, 'b': 10000},
      );
      expect(splitLike(const {}, need: const Money.eur(20000)), isEmpty);
    });
  });

  group('withShare', () {
    const shares = {
      'a': Money.eur(50000),
      'b': Money.eur(30000),
      'c': Money.eur(20000),
    };

    test('divides the rest between the others as they did', () {
      expect(_cents(withShare(shares, 'a', const Money.eur(75000))), {
        'a': 75000,
        'b': 15000,
        'c': 10000,
      });
    });

    test('never asks for more than the need', () {
      expect(_cents(withShare(shares, 'a', const Money.eur(120000))), {
        'a': 100000,
        'b': 0,
        'c': 0,
      });
    });

    test('shares again what one of them paid alone', () {
      final alone = withShare(shares, 'a', const Money.eur(100000));

      expect(_cents(withShare(alone, 'a', const Money.eur(40000))), {
        'a': 40000,
        'b': 30000,
        'c': 30000,
      });
    });

    test('leaves everything to someone alone', () {
      const alone = {'a': Money.eur(50000)};

      expect(withShare(alone, 'a', const Money.eur(100)), alone);
    });
  });

  group('partAt', () {
    int part(int cents, int need) => partAt(cents, need: Money.eur(need)).cents;

    test('is a round amount, one of a hundred at most', () {
      expect(part(1234, 10000), 1200);
      expect(part(1234, 50000), 1000);
      expect(part(51234, 100000), 51000);
      expect(part(51600, 500000), 50000);
      expect(part(51600, 500100), 50000);
      expect(part(57600, 500100), 60000);
    });

    test('ends on the need, round or not', () {
      expect(part(99950, 99950), 99950);
      expect(part(99900, 99950), 99950);
      expect(part(0, 99950), 0);
    });
  });
}
