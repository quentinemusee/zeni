import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

AccountTransaction _expense({
  int cents = -9000,
  bool pending = false,
  bool transfer = false,
  String? sharedSpaceId,
}) => AccountTransaction(
  id: 't1',
  accountId: 'a1',
  spaceId: 'p',
  bookedAt: DateTime(2026, 12, 5),
  amount: Money.eur(cents),
  rawLabel: 'COURSES',
  normalizedLabel: 'COURSES',
  isPending: pending,
  isTransfer: transfer,
  sharedSpaceId: sharedSpaceId,
  paidBy: sharedSpaceId == null ? null : 'u1',
);

bool _canShare(
  AccountTransaction transaction, {
  AccountKind kind = AccountKind.checking,
  String accountSpaceId = 'p',
}) => canShare(
  transaction,
  accountKind: kind,
  accountSpaceId: accountSpaceId,
  personalSpaceId: 'p',
);

void main() {
  test('expenses are shared with the groups that take them', () {
    const personal = Space(id: 'p', kind: SpaceKind.personal);
    const home = Space(id: 'h', kind: SpaceKind.shared, name: 'Home');
    const club = Space(
      id: 'c',
      kind: SpaceKind.shared,
      name: 'Club',
      sharedExpenseMode: SharedExpenseMode.ignore,
    );
    const trip = Space(
      id: 't',
      kind: SpaceKind.shared,
      name: 'Trip',
      sharedExpenseMode: SharedExpenseMode.commonUnbalanced,
    );
    expect(spacesToShareWith([personal, home, club, trip]), [home, trip]);
  });

  group('canShare', () {
    test('takes a booked expense of a personal current account', () {
      expect(_canShare(_expense()), isTrue);
      expect(_canShare(_expense(cents: 2000)), isTrue);
    });

    test('refuses anything else', () {
      expect(_canShare(_expense(), kind: AccountKind.savings), isFalse);
      expect(_canShare(_expense(), accountSpaceId: 'h'), isFalse);
      expect(_canShare(_expense(pending: true)), isFalse);
      expect(_canShare(_expense(transfer: true)), isFalse);
      expect(_canShare(_expense(sharedSpaceId: 'h')), isFalse);
      expect(_canShare(_expense(cents: 0)), isFalse);
      expect(_expense(sharedSpaceId: 'h').isShared, isTrue);
    });
  });

  group('sharesAddUp', () {
    const amount = Money.eur(-1001);

    test('accepts parts of the expense adding up to it', () {
      expect(
        sharesAddUp(amount, const [
          (userId: 'u1', amount: Money.eur(-1001)),
          (userId: 'u2', amount: Money.eur(0)),
        ]),
        isTrue,
      );
    });

    test('refuses a wrong total, sign or currency', () {
      expect(
        sharesAddUp(amount, const [(userId: 'u1', amount: Money.eur(-1000))]),
        isFalse,
      );
      expect(
        sharesAddUp(amount, const [
          (userId: 'u1', amount: Money.eur(-1101)),
          (userId: 'u2', amount: Money.eur(100)),
        ]),
        isFalse,
      );
      expect(
        sharesAddUp(amount, [
          (userId: 'u1', amount: Money(-1001, Currency.fromCode('USD'))),
        ]),
        isFalse,
      );
    });
  });

  test('a default split gives every member a whole part of 100', () {
    expect(validSplit({'u1': 70, 'u2': 30}, ['u1', 'u2']), isTrue);
    expect(validSplit({'u1': 100, 'u2': 0}, ['u1', 'u2']), isTrue);
    expect(validSplit({'u1': 70, 'u2': 20}, ['u1', 'u2']), isFalse);
    expect(validSplit({'u1': 70, 'u3': 30}, ['u1', 'u2']), isFalse);
    expect(validSplit({'u1': 100}, ['u1', 'u2']), isFalse);
    expect(validSplit({'u1': 130, 'u2': -30}, ['u1', 'u2']), isFalse);
  });
}
