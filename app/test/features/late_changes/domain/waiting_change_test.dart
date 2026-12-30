import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

import 'changes.dart';

void main() {
  /// What comes back of [change] once written on the phone.
  Change kept(Change change) =>
      Change.fromJson(jsonDecode(jsonEncode(change.toJson())));

  test('the kinds and the words are those of the server', () {
    expect(ChangeKind.named('balance'), ChangeKind.balance);
    expect(ChangeKind.named('transfer'), isNull);
    expect(ChangeWord.of('gone_transaction'), ChangeWord.goneTransaction);
    expect(ChangeWord.of('not_yours'), ChangeWord.notYours);
    expect(ChangeWord.of('later'), isNull);
    expect(ChangeWord.of(null), isNull);
  });

  test('a sort is read back as it was kept', () {
    final change = kept(
      sort('t1', 'food', seen: ['misc'], also: ['t2', 't3']),
    ) as SortChange;
    expect(change.kind, ChangeKind.sort);
    expect(change.target, 't1');
    expect(change.categoryId, 'food');
    expect(change.applyToPast, isTrue);
    expect(change.also, ['t2', 't3']);
    expect(change.seen, seenIn(['misc']));
    expect(change.wanted, seenIn(['food']));
    expect(change.spaceId, 's1');
    expect(change.label, 'Label of t1');
    expect(change.amount, const Money.eur(-1000));
    expect(change.categoryName, 'Name of food');
    expect((kept(sort('t1', 'food', seen: null)) as SortChange).seen, isNull);
  });

  test('a split is read back as it was kept', () {
    final change = kept(
      split('t1', {'food': -400, 'gifts': -600}, seen: seenIn(['a'])),
    ) as SplitChange;
    expect(change.kind, ChangeKind.split);
    expect(change.parts, [
      (categoryId: 'food', cents: -400),
      (categoryId: 'gifts', cents: -600),
    ]);
    expect(change.wanted, change.parts);
    expect(change.seen, seenIn(['a']));
    expect(change.target, 't1');
    expect(change.spaceId, 's1');
    expect(change.label, 'Label of t1');
    expect(change.amount, const Money.eur(-1000));
  });

  test('a balance is read back as it was kept', () {
    final change = kept(balance('a1', 5000, seen: 4000)) as BalanceChange;
    expect(change.kind, ChangeKind.balance);
    expect(change.target, 'a1');
    expect(change.balance, const Money.eur(5000));
    expect(change.seenCents, 4000);
    expect(change.spaceId, 's2');
    expect(change.name, 'Name of a1');
    expect(
      (kept(balance('a1', 1, seen: null)) as BalanceChange).seenCents,
      isNull,
    );
    expect(change.withSeen(null).seenCents, isNull);
  });

  test('what was read is read back', () {
    final change = kept(ReadChange(madeAt)) as ReadChange;
    expect(change.until, madeAt);
    expect(change.kind, ChangeKind.read);
    expect(change.target, 'inbox');
    expect(change.spaceId, isNull);
  });

  test('what cannot be read is lost, and says so', () {
    for (final json in <Object?>[
      null,
      'sort',
      <String, Object?>{},
      {...sort('t1', 'food').toJson(), 'v': 2},
      {...sort('t1', 'food').toJson(), 'currency': 'euros'},
      {
        ...split('t1', {'a': 1}).toJson(),
        'currency': '€',
      },
      {...balance('a1', 1).toJson(), 'currency': ''},
      {...ReadChange(madeAt).toJson(), 'until': 'yesterday'},
      {...balance('a1', 1).toJson(), 'kind': 'transfer'},
    ]) {
      expect(Change.fromJson(json), isA<LostChanges>(), reason: '$json');
    }
    const lost = LostChanges();
    expect(lost.kind, isNull);
    expect(lost.target, 'lost');
    expect(lost.spaceId, isNull);
    expect(lost.toJson(), isEmpty);
  });

  test('parts that cannot be read are left out', () {
    final json = sort('t1', 'food').toJson()
      ..['seen'] = [
        {'category_id': 'a', 'amount_cents': 'ten'},
        {'amount_cents': 10},
        'b',
      ];
    expect((Change.fromJson(json) as SortChange).seen, seenIn(['a']));
  });

  test('the server reads the parts with their amounts, when known', () {
    expect(Change.partsToJson(null), isNull);
    expect(
      Change.partsToJson([
        (categoryId: 'a', cents: 10),
        (categoryId: 'b', cents: null),
      ]),
      [
        {'category_id': 'a', 'amount_cents': 10},
        {'category_id': 'b'},
      ],
    );
  });

  test('the same parts, whatever their order', () {
    const a10 = (categoryId: 'a', cents: 10);
    const b20 = (categoryId: 'b', cents: 20);
    expect(Change.sameParts([a10, b20], [b20, a10]), isTrue);
    expect(Change.sameParts([a10], [(categoryId: 'a', cents: 11)]), isFalse);
    // Without all the amounts, the categories tell.
    expect(Change.sameParts([a10], seenIn(['a'])), isTrue);
    expect(Change.sameParts([a10, b20], seenIn(['a'])), isFalse);
    expect(Change.sameParts(const [], const []), isTrue);
  });

  test('a change tells where it stands', () {
    final change = waiting('c1', sort('t1', 'food'));
    expect(change.isLive, isTrue);
    expect(change.isTold, isTrue);
    expect(change.target, 't1');
    expect(change.copyWith(state: .returned, word: .kept).isLive, isFalse);
    expect(waiting('c2', ReadChange(madeAt)).isTold, isFalse);
    final moved = change.copyWith(
      change: balance('a1', 1),
      left: true,
      attempts: 2,
    );
    expect(moved.target, 'a1');
    expect(moved.left, isTrue);
    expect(moved.attempts, 2);
    expect(moved.id, 'c1');
    expect(moved.userId, 'me');
    expect(moved.madeAt, madeAt);
    expect(
      '$change',
      'WaitingChange(c1, ChangeKind.sort, ChangeState.waiting, null)',
    );
  });
}
