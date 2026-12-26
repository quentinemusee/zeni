import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/balance_history.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

final today = DateTime(2026, 12, 16, 9);

Account account({int? expected}) => Account(
  id: 'a',
  spaceId: 's',
  kind: AccountKind.checking,
  name: 'A',
  balance: const Money.eur(10000),
  expectedBalance: expected == null ? null : Money.eur(expected),
);

AccountTransaction transaction(
  int day,
  int cents, {
  String accountId = 'a',
  bool pending = false,
  Currency currency = Currency.eur,
}) => AccountTransaction(
  id: '$day $cents',
  accountId: accountId,
  spaceId: 's',
  bookedAt: DateTime(2026, 12, day),
  amount: Money(cents, currency),
  rawLabel: '',
  normalizedLabel: '',
  isPending: pending,
);

void main() {
  group('balanceHistory', () {
    test('goes back from the balance of today', () {
      final history = balanceHistory(account(), [
        transaction(16, -500),
        transaction(14, 2000),
        transaction(14, -100),
        transaction(13, -700),
        transaction(14, -9999, accountId: 'b'),
        transaction(14, -9999, currency: Currency('USD')),
        transaction(15, -9999, pending: true),
      ], today: today);
      expect(
        [for (final day in history) (day.date.day, day.balance.cents)],
        [(13, 8600), (14, 10500), (15, 10500), (16, 10000)],
      );
    });

    test('counts pending operations with an expected balance', () {
      final history = balanceHistory(
        account(expected: 9000),
        [
          transaction(15, -1000, pending: true),
          // Dated after today by the bank.
          transaction(18, -400, pending: true),
          transaction(1, -100),
        ],
        today: today,
        days: 3,
      );
      expect(
        [for (final day in history) (day.date.day, day.balance.cents)],
        [(14, 10400), (15, 9400), (16, 9000)],
      );
    });

    test('is empty when the transactions tell nothing', () {
      expect(balanceHistory(account(), const [], today: today), isEmpty);
    });
  });
}
