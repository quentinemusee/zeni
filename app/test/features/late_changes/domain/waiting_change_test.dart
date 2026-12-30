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
    expect(ChangeKind.named('settle'), ChangeKind.settle);
    expect(ChangeWord.of('gone_space'), ChangeWord.goneSpace);
    expect(ChangeWord.of('gone_member'), ChangeWord.goneMember);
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

  test('a sharing is read back as it was kept', () {
    final wanted = sharedWith('g1', -800, {'me': -300, 'u2': -500});
    final change =
        kept(share('t1', wanted, seen: sharedWith('g2', -1000))) as ShareChange;
    expect(change.kind, ChangeKind.share);
    expect(change.target, 'share/t1');
    expect(change.about, 't1');
    expect(change.adds, isFalse);
    expect(change.wanted.sameAs(wanted), isTrue);
    expect(change.seen?.spaceId, 'g2');
    expect(change.seen?.shares, isNull);
    expect(change.spaceId, 's1');
    expect(change.spaceIds, {'s1', 'g1', 'g2'});
    expect(change.label, 'Label of t1');
    expect(change.currency, Currency.eur);
    expect(change.payerId, 'me');
    expect(change.balanced, isTrue);
    expect(change.spaceName, 'Name of the group');

    final taken = kept(share('t1', const Sharing.none(), seen: null));
    expect((taken as ShareChange).wanted.isShared, isFalse);
    expect(taken.seen, isNull);
    expect(taken.spaceIds, {'s1'});
    expect(taken.keepsParts, isFalse);
    expect(taken.withSeen(wanted).seen, same(wanted));
  });

  test('new shares alone keep the parts of the transaction', () {
    final wanted = sharedWith('g1', -800, {'me': -800});
    bool keepsParts(Sharing? seen) =>
        share('t1', wanted, seen: seen).keepsParts;
    expect(keepsParts(sharedWith('g1', -800)), isTrue);
    expect(keepsParts(sharedWith('g1', -900)), isFalse);
    expect(keepsParts(sharedWith('g2', -800)), isFalse);
    expect(keepsParts(const Sharing.none()), isFalse);
    expect(keepsParts(null), isFalse);
  });

  test('two sharings are the same when nothing sets them apart', () {
    final one = sharedWith('g1', -800, {'me': -300, 'u2': -500});
    // A part of nothing is no part, and the order says nothing.
    expect(
      one.sameAs(sharedWith('g1', -800, {'u3': 0, 'u2': -500, 'me': -300})),
      isTrue,
    );
    expect(one.sameAs(sharedWith('g1', -800, {'me': -800})), isFalse);
    // The split of the group may be another one.
    expect(one.sameAs(sharedWith('g1', -800)), isFalse);
    expect(const Sharing.none().sameAs(const Sharing.none()), isTrue);
    expect(const Sharing.none().toJson(), isEmpty);
    expect(one.toJson(), {
      'space_id': 'g1',
      'amount_cents': -800,
      'shares': [
        {'user_id': 'me', 'amount_cents': -300},
        {'user_id': 'u2', 'amount_cents': -500},
      ],
    });
  });

  test('a repayment is read back as it was kept', () {
    final change = kept(settle(5000, seen: ['p1'])) as SettleChange;
    expect(change.kind, ChangeKind.settle);
    expect(change.target, 'settle/g1/me/u2/EUR');
    expect(change.target, SettleChange.debt('g1', 'me', 'u2', Currency.eur));
    expect(change.about, change.target);
    expect(change.adds, isTrue);
    expect(change.spaceId, 'g1');
    expect(change.spaceIds, {'g1'});
    expect(change.fromUser, 'me');
    expect(change.toUser, 'u2');
    expect(change.amount, const Money.eur(5000));
    expect(change.seen, ['p1']);
    expect(change.spaceName, 'Name of the group');
    expect(change.fromName, 'Me');
    expect(change.toName, 'Name of u2');
    expect(change.withSeen(['p2']).seen, ['p2']);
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
      {...share('t1', const Sharing.none()).toJson(), 'currency': '€'},
      {...settle(1).toJson(), 'currency': '€'},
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
    expect(change.about, 't1');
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
