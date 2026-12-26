import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/label_group.dart';
import 'package:zeni/features/transactions/domain/usecases/suggest_categories.dart';

var _ids = 0;

AccountTransaction transaction(
  String label,
  int cents, {
  String? id,
  String? category,
  int day = 1,
  String space = 's1',
  bool transfer = false,
}) => AccountTransaction(
  id: id ?? 't${_ids++}',
  accountId: 'a1',
  spaceId: space,
  bookedAt: DateTime(2026, 12, day),
  amount: Money.eur(cents),
  rawLabel: label,
  normalizedLabel: label,
  categoryId: category,
  isTransfer: transfer,
);

Category category(
  String key, {
  String space = 's1',
  int position = 0,
  CategorySystemKind? kind,
  bool hidden = false,
}) => Category(
  id: '$space/$key',
  spaceId: space,
  nameKey: key,
  position: position,
  systemKind: kind,
  hidden: hidden,
);

void main() {
  group('LabelGroup', () {
    test('groups by label, the most useful decisions first', () {
      final groups = LabelGroup.of([
        transaction('CAFE', -200, id: 'c1', day: 2),
        transaction('CAFE', -300, id: 'c3', day: 9),
        transaction('CAFE', -250, id: 'c2', day: 9),
        transaction('CAFE', 200, id: 'refund'),
        transaction('HOTEL', -20000, id: 'hotel'),
        transaction('CAFE', -100, id: 'other-space', space: 's2'),
        transaction('', -100, id: 'x1'),
        transaction('', -100, id: 'x2'),
      ]);
      expect(
        [for (final group in groups) group.latest.id],
        ['c2', 'hotel', 'refund', 'other-space', 'x1', 'x2'],
      );
      expect(groups.first.count, 3);
      expect(groups.first.total, const Money.eur(-750));
      expect(groups.first.isIncoming, isFalse);
      expect(groups[2].isIncoming, isTrue);
      expect(
        [for (final t in groups.first.transactions) t.id],
        ['c2', 'c3', 'c1'],
      );
    });
  });

  group('SuggestCategories', () {
    final categories = [
      category('income', kind: CategorySystemKind.income),
      category('transfer', kind: CategorySystemKind.transfer, position: 1),
      category(
        'uncategorized',
        kind: CategorySystemKind.uncategorized,
        position: 2,
      ),
      category('groceries', position: 3),
      category('restaurants', position: 4),
      category('pharmacy', position: 5),
      category('gifts', position: 6),
      category('sport', position: 7, hidden: true),
      category('pharmacy', space: 's2'),
    ];
    final suggest = SuggestCategories(
      categories: categories,
      history: [
        for (var i = 0; i < 5; i++)
          transaction('CARREFOUR LYON', -5000, category: 's1/groceries'),
        transaction('CHEZ PAUL LYON', -1800, category: 's1/restaurants'),
        transaction('CHEZ PAUL', -1900, category: 's1/restaurants'),
        transaction('INTERSPORT', -1900, category: 's1/sport'),
        transaction(
          'VIR LIVRET',
          -1900,
          category: 's1/groceries',
          transfer: true,
        ),
        transaction('REMBOURSEMENT PAUL', 1900, category: 's1/restaurants'),
      ],
    );
    List<String> of(String label, int cents, {int count = 4}) =>
        suggest(LabelGroup([transaction(label, cents)]), count: count);

    test('starts with what the user chose for close labels', () {
      expect(of('PAUL EXPRESS', -900).first, 's1/restaurants');
      expect(of('CARREFOUR CITY', -900).first, 's1/groceries');
    });

    test('knows the words of trades', () {
      expect(of('PHARMACIE CENTRALE', -900).first, 's1/pharmacy');
      expect(of('FLEURISTE DU COIN', -900).first, 's1/gifts');
      expect(of('BOULANGERIES RIVIERE', -900).first, 's1/groceries');
      // Hidden categories are never proposed.
      expect(of('CLUB SPORT', -900), isNot(contains('s1/sport')));
    });

    test('falls back on the most used categories', () {
      expect(of('ZZZ', -900), ['s1/groceries', 's1/restaurants']);
      expect(of('ZZZ', -900, count: 1), ['s1/groceries']);
    });

    test('proposes income for money coming in, only', () {
      expect(of('EMPLOYEUR', 200000).first, 's1/income');
      expect(of('REMBOURSEMENT PAUL', 900), contains('s1/restaurants'));
      final paid = SuggestCategories(
        categories: categories,
        history: [transaction('X', -100, category: 's1/income')],
      );
      expect(paid(LabelGroup([transaction('X', -100)])), isEmpty);
    });

    test('orders equal scores like the categories', () {
      final even = SuggestCategories(
        categories: categories,
        history: [
          transaction('A', -100, category: 's1/gifts'),
          transaction('B', -100, category: 's1/pharmacy'),
        ],
      );
      expect(even(LabelGroup([transaction('C', -100)])), [
        's1/pharmacy',
        's1/gifts',
      ]);
    });
  });
}
