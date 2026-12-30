import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/group_returned.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/usecases/identical_transactions.dart';

import 'changes.dart';

AccountTransaction tx(
  String id, {
  String? category,
  int splits = 1,
  bool manual = false,
  String label = 'label',
  String space = 's1',
  bool transfer = false,
}) => AccountTransaction(
  id: id,
  accountId: 'a1',
  spaceId: space,
  bookedAt: DateTime(2026, 12, 3),
  amount: const Money.eur(-1000),
  rawLabel: label,
  normalizedLabel: label,
  categoryId: category,
  splitCount: splits,
  manuallyCategorized: manual,
  isTransfer: transfer,
);

TransactionSplit part(String transaction, String category, int cents) =>
    TransactionSplit(
      id: '$transaction-$category',
      transactionId: transaction,
      categoryId: category,
      amount: Money.eur(cents),
    );

void main() {
  final returned = waiting(
    'r1',
    sort('t1', 'gifts'),
    state: .returned,
    word: .kept,
  );

  group('transactions', () {
    final saved = [
      tx('t1', category: 'misc'),
      tx('t2', category: 'misc'),
      tx('t3', category: 'rent', manual: true),
      tx('t4', splits: 2),
    ];

    test('show what the server said when nothing waits', () {
      expect(layOverTransactions(saved, [returned]), saved);
    });

    test('show the category chosen, with those that follow', () {
      final shown = layOverTransactions(saved, [
        waiting('c1', sort('t1', 'food', also: ['t2', 't3', 't4', 't9'])),
      ]);
      expect(
        [for (final t in shown) t.categoryId],
        ['food', 'food', 'rent', null],
      );
      expect(shown[0].manuallyCategorized, isTrue);
      expect(shown[1].manuallyCategorized, isFalse);
      expect(shown[3].isSplit, isTrue);
      expect(shown[0].amount, saved[0].amount);
    });

    test('show a split, and a transaction that is gone shows nothing', () {
      final shown = layOverTransactions(saved, [
        waiting('c1', split('t1', {'a': -400, 'b': -600})),
        waiting('c2', sort('gone', 'food')),
        waiting('c3', balance('a1', 1)),
      ]);
      expect(shown, hasLength(4));
      expect(shown[0].isSplit, isTrue);
      expect(shown[0].categoryId, isNull);
      expect(shown[0].splitCount, 2);
    });
  });

  group('a shared expense', () {
    final saved = [tx('t1', category: 'misc', manual: true), tx('t2')];
    final whole = sharedWith('g1', -1000);

    test('shows its group, its categories for the server to tell', () {
      final shown = layOverTransactions(saved, [
        waiting('c1', share('t1', whole)),
        waiting('c2', share('t2', sharedWith('g1', -400))),
      ]);
      expect(shown[0].sharedSpaceId, 'g1');
      expect(shown[0].paidBy, 'me');
      expect(shown[0].categoryId, isNull);
      expect(shown[0].isSplit, isFalse);
      // A part of it stays with the user.
      expect(shown[1].splitCount, 2);
    });

    test('is back with the user, and sorted there', () {
      final shown = layOverTransactions(saved, [
        waiting('c1', share('t1', whole)),
        waiting('c2', share('t1', const Sharing.none(), seen: whole)),
        waiting('c3', sort('t1', 'food')),
      ]);
      expect(shown[0].sharedSpaceId, isNull);
      expect(shown[0].paidBy, isNull);
      expect(shown[0].categoryId, 'food');
      expect(shown[0].splitCount, 1);
    });

    test('divided again keeps its parts', () {
      final changes = [waiting('c1', share('t1', whole, seen: whole))];
      expect(layOverTransactions(saved, changes)[0], same(saved[0]));
      final parts = [part('t1', 'misc', -1000)];
      expect(layOverSplits('t1', parts, changes), same(parts));
      expect(
        layOverSplits('t1', parts, [waiting('c1', share('t1', whole))]),
        isEmpty,
      );
    });

    test('stands with the others of the group', () {
      final expense = (
        transactionId: 't9',
        spaceId: 'g1',
        amount: const Money.eur(-700),
        payerId: 'u2',
        balanced: true,
        shares: [(userId: 'me', amount: const Money.eur(-700))],
      );
      final shown = layOverExpenses(
        [
          expense,
          (
            transactionId: 't8',
            spaceId: 'g1',
            amount: const Money.eur(-700),
            payerId: 'me',
            balanced: true,
            shares: const [],
          ),
        ],
        [
          waiting('c1', share('t1', whole)),
          waiting(
            'c2',
            share('t2', sharedWith('g1', -400, {'me': -100, 'u2': -300})),
          ),
          waiting('c3', share('t8', const Sharing.none(), seen: null)),
          waiting('c4', sort('t1', 'food')),
          waiting('r1', share('t7', whole), state: .returned, word: .kept),
        ],
      );
      expect([for (final e in shown) e.transactionId], ['t9', 't1', 't2']);
      expect(shown[0], same(expense));
      expect(shown[1].amount, const Money.eur(-1000));
      expect(shown[1].payerId, 'me');
      expect(shown[1].balanced, isTrue);
      // The split of the group is for the server to work out.
      expect(shown[1].shares, isEmpty);
      expect(shown[2].shares, [
        (userId: 'me', amount: const Money.eur(-100)),
        (userId: 'u2', amount: const Money.eur(-300)),
      ]);
    });
  });

  test('a repayment noted stands first, until the server shows it', () {
    Settlement payment(String id, int cents) => (
      id: id,
      spaceId: 'g1',
      fromUser: 'me',
      toUser: 'u2',
      amount: Money.eur(cents),
      transactionId: null,
      createdAt: madeAt,
    );
    final saved = [payment('p1', 5000)];
    final changes = [
      waiting('c1', settle(5000, seen: ['p1'])),
      waiting('c2', settle(100, to: 'u3')),
      waiting('c3', sort('t1', 'food')),
      waiting('r1', settle(7000), state: .returned, word: .kept),
    ];
    final shown = layOverSettlements('g1', saved, changes);
    expect([for (final p in shown) p.id], ['c2', 'c1', 'p1']);
    expect(shown[1], (
      id: 'c1',
      spaceId: 'g1',
      fromUser: 'me',
      toUser: 'u2',
      amount: const Money.eur(5000),
      transactionId: null,
      createdAt: madeAt,
    ));
    expect(layOverSettlements('g2', const [], changes), isEmpty);
    // The sync brought it, and the change is about to be forgotten.
    final synced = [payment('p2', 5000), ...saved];
    expect(
      [for (final p in layOverSettlements('g1', synced, changes)) p.id],
      ['c2', 'p2', 'p1'],
    );
  });

  test('the parts of a transaction are those the user left', () {
    final saved = [part('t1', 'misc', -1000)];
    final changes = [
      waiting('c1', split('t1', {'a': -400, 'b': -600})),
      returned,
    ];
    expect(layOverSplits('t2', saved, changes), same(saved));
    final parts = layOverSplits('t1', saved, changes);
    expect(
      [for (final p in parts) '${p.categoryId} ${p.amount.cents}'],
      ['b -600', 'a -400'],
    );
    expect(parts.first.transactionId, 't1');
    // Sorted, it is one part of its whole amount.
    final sorted = layOverSplits('t1', saved, [
      waiting('c2', sort('t1', 'food')),
    ]);
    expect(sorted.single.amount, const Money.eur(-1000));
  });

  test('the split transactions are those the user left split', () {
    final saved = {
      't1': [part('t1', 'a', -1), part('t1', 'b', -2)],
      't2': [part('t2', 'a', -1), part('t2', 'b', -2)],
    };
    final shown = layOverParts(saved, [
      waiting('c1', sort('t1', 'food')),
      waiting('c2', split('t3', {'a': -400, 'b': -600})),
      waiting('c3', ReadChange(madeAt)),
    ]);
    expect(shown.keys, ['t2', 't3']);
    expect(shown['t2'], same(saved['t2']));
  });

  test('an account shows the balance noted', () {
    Account account(String id) => Account(
      id: id,
      spaceId: 's2',
      kind: AccountKind.savings,
      name: 'Name of $id',
      balance: const Money.eur(100),
      institutionName: 'Bank',
    );
    final shown = layOverAccounts(
      [account('a1'), account('a2')],
      [
        waiting('c1', balance('a1', 5000)),
        waiting('c2', sort('t1', 'food')),
        waiting('r2', balance('a2', 1), state: .returned, word: .kept),
      ],
    );
    expect(shown[0].balance, const Money.eur(5000));
    expect(shown[0].balanceAt, madeAt);
    expect(shown[0].name, 'Name of a1');
    expect(shown[0].institutionName, 'Bank');
    expect(shown[0].kind, AccountKind.savings);
    expect(shown[1].balance, const Money.eur(100));
  });

  test('the alerts are read up to where they were seen', () {
    AppNotification alert(String id, DateTime at, {bool read = false}) =>
        AppNotification(
          id: id,
          event: BankExpiring(
            connectionId: 'c',
            institutionName: 'Bank',
            expiresAt: at,
          ),
          createdAt: at,
          isRead: read,
          spaceId: 's1',
        );
    final saved = [
      alert('n3', madeAt.add(const Duration(hours: 1))),
      alert('n2', madeAt),
      alert('n1', madeAt.subtract(const Duration(hours: 1)), read: true),
    ];
    expect(layOverInbox(saved, [waiting('c1', sort('t1', 'a'))]), saved);
    final shown = layOverInbox(saved, [waiting('c1', ReadChange(madeAt))]);
    expect([for (final n in shown) n.isRead], [false, true, true]);
    expect(shown[1].id, 'n2');
    expect(shown[1].spaceId, 's1');
    expect(shown[1].createdAt, madeAt);
    expect(shown[1].event, same(saved[1].event));
    expect(shown[2], same(saved[2]));
  });

  test('the spaces and the targets of what waits', () {
    final changes = [
      waiting('c1', sort('t1', 'food', also: ['t2'])),
      waiting('c2', balance('a1', 1)),
      waiting('c3', ReadChange(madeAt)),
      waiting('c4', sort('t5', 'food')),
      returned,
      waiting('r2', balance('a9', 1), state: .returned, word: .goneAccount),
    ];
    expect(touchedSpaces(changes), {'s1', 's2'});
    expect(targetsOf(changes), {'t1', 't2', 'a1', 't5'});
    expect(touchedSpaces([returned]), isEmpty);
    final group = [
      waiting('c1', share('t1', sharedWith('g1', -1))),
      waiting('c2', settle(5000)),
    ];
    expect(touchedSpaces(group), {'s1', 'g1'});
    expect(targetsOf(group), {'t1', 'settle/g1/me/u2/EUR'});
  });

  test('what came back makes one card each, but for what is gone', () {
    final gone1 = waiting(
      'g1',
      sort('t1', 'a'),
      state: .returned,
      word: .goneTransaction,
    );
    final gone2 = waiting(
      'g2',
      sort('t2', 'a'),
      state: .returned,
      word: .goneTransaction,
    );
    final unknown = waiting('u1', balance('a1', 1), state: .returned);
    final cards = groupReturned([
      waiting('c1', sort('t9', 'a')),
      gone1,
      returned,
      gone2,
      unknown,
    ]);
    expect(
      [for (final card in cards) card.word],
      [ChangeWord.goneTransaction, ChangeWord.kept, ChangeWord.failed],
    );
    expect(cards[0].changes, [gone1, gone2]);
    expect(cards[0].first, same(gone1));
    expect(cards[1].changes, [returned]);

    // An expense that was to be shared has more to say.
    final share1 = waiting(
      'g3',
      share('t3', sharedWith('g1', -1)),
      state: .returned,
      word: .goneTransaction,
    );
    expect(
      [
        for (final card in groupReturned([gone1, share1, gone2])) card.changes,
      ],
      [
        [gone1, gone2],
        [share1],
      ],
    );
  });

  test('the transactions that read alike and that a rule may move', () {
    final all = [
      tx('t1', label: 'cafe'),
      tx('t2', label: 'cafe'),
      tx('t3', label: 'cafe', manual: true),
      tx('t4', label: 'cafe', splits: 2),
      tx('t5', label: 'cafe', transfer: true),
      tx('t6', label: 'cafe', space: 's2'),
      tx('t7', label: 'tea'),
      tx('t8', label: ''),
    ];
    expect([for (final t in identicalTransactions(all, 't1')) t.id], ['t2']);
    expect(identicalTransactions(all, 't8'), isEmpty);
    expect(identicalTransactions(all, 'gone'), isEmpty);
  });
}
