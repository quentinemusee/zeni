import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/merge_change.dart';

import 'changes.dart';

void main() {
  test('a first change of its target goes after the others', () {
    final next = waiting('c2', sort('t2', 'food'));
    final merged = mergeChange([waiting('c1', sort('t1', 'food'))], next);
    expect((merged as Added).change, same(next));
    expect((mergeChange(const [], next) as Added).change, same(next));
  });

  test('a change that came back does not count', () {
    final next = waiting('c2', sort('t1', 'food'));
    final merged = mergeChange([
      waiting('c1', sort('t1', 'gifts'), state: .returned, word: .kept),
    ], next);
    expect(merged, isA<Added>());
  });

  group('before the first one left', () {
    test('two sorts are one: seen first, chosen last', () {
      final merged = mergeChange(
        [
          waiting('c1', sort('t1', 'food', seen: ['misc'])),
        ],
        waiting('c2', sort('t1', 'gifts', seen: ['food']), left: true),
      ) as Replaced;
      expect(merged.change.id, 'c1');
      expect(merged.change.left, isTrue);
      final change = merged.change.change as SortChange;
      expect(change.categoryId, 'gifts');
      expect(change.seen, seenIn(['misc']));
    });

    test('going back to what was seen leaves nothing', () {
      final merged = mergeChange([
        waiting('c1', sort('t1', 'food', seen: ['misc'])),
      ], waiting('c2', sort('t1', 'misc', seen: ['food'])));
      expect((merged as Removed).id, 'c1');
    });

    test('a split takes the place of a sort', () {
      final merged = mergeChange([
        waiting('c1', sort('t1', 'food', seen: ['misc'])),
      ], waiting('c2', split('t1', {'a': -400, 'b': -600}))) as Replaced;
      final change = merged.change.change as SplitChange;
      expect(change.seen, seenIn(['misc']));
      expect(change.parts, hasLength(2));
    });

    test('a change put above everything stays above everything', () {
      final merged = mergeChange([
        waiting('c1', sort('t1', 'food', seen: ['misc'])),
      ], waiting('c2', sort('t1', 'misc', seen: null))) as Replaced;
      expect((merged.change.change as SortChange).seen, isNull);
    });

    test('two balances are one', () {
      final merged = mergeChange([
        waiting('c1', balance('a1', 200)),
      ], waiting('c2', balance('a1', 300, seen: 200))) as Replaced;
      final change = merged.change.change as BalanceChange;
      expect(change.balance.cents, 300);
      expect(change.seenCents, 100);
      expect(
        mergeChange([
          waiting('c1', balance('a1', 200)),
        ], waiting('c2', balance('a1', 100, seen: 200))),
        isA<Removed>(),
      );
      final forced = mergeChange([
        waiting('c1', balance('a1', 200)),
      ], waiting('c2', balance('a1', 100, seen: null))) as Replaced;
      expect((forced.change.change as BalanceChange).seenCents, isNull);
    });

    test('what is read is read up to the latest', () {
      final early = ReadChange(madeAt);
      final late = ReadChange(madeAt.add(const Duration(hours: 1)));
      Change merged(Change first, Change second) => (mergeChange([
        waiting('c1', first),
      ], waiting('c2', second)) as Replaced).change.change;
      expect(merged(early, late), same(late));
      expect(merged(late, early), same(late));
    });
  });

  group('once the first one left', () {
    test('a sort follows, made on what the first leaves', () {
      final merged = mergeChange([
        waiting('c1', sort('t1', 'food', seen: ['misc']), left: true),
      ], waiting('c2', sort('t1', 'gifts', seen: ['misc']))) as Added;
      expect(merged.change.id, 'c2');
      expect((merged.change.change as SortChange).seen, seenIn(['food']));
    });

    test('a balance follows, made on what the first leaves', () {
      final merged = mergeChange([
        waiting('c1', balance('a1', 200), left: true),
      ], waiting('c2', balance('a1', 300))) as Added;
      expect((merged.change.change as BalanceChange).seenCents, 200);
    });

    test('what is put above everything stays so', () {
      final sorted = mergeChange([
        waiting('c1', sort('t1', 'food'), left: true),
      ], waiting('c2', sort('t1', 'gifts', seen: null))) as Added;
      expect((sorted.change.change as SortChange).seen, isNull);
      final noted = mergeChange([
        waiting('c1', balance('a1', 200), left: true),
      ], waiting('c2', balance('a1', 300, seen: null))) as Added;
      expect((noted.change.change as BalanceChange).seenCents, isNull);
      final read = ReadChange(madeAt);
      final again = mergeChange([
        waiting('c1', ReadChange(madeAt), left: true),
      ], waiting('c2', read)) as Added;
      expect(again.change.change, same(read));
    });
  });

  test('a change that came back gives way to a later one of its target', () {
    expect(
      staleReturned([
        waiting('c1', sort('t1', 'food'), state: .returned, word: .kept),
        waiting('c2', sort('t2', 'food'), state: .returned, word: .kept),
        waiting('c3', sort('t1', 'gifts')),
      ]),
      ['c1'],
    );
  });
}
