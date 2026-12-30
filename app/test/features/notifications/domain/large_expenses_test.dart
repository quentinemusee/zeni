import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/notifications/domain/usecases/large_expenses.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

void main() {
  final today = DateTime(2026, 12, 16);

  AccountTransaction transaction(
    String id,
    int cents, {
    int daysAgo = 10,
    Currency currency = Currency.eur,
    bool isPending = false,
  }) => AccountTransaction(
    id: id,
    accountId: 'a',
    spaceId: 's',
    bookedAt: DateTime(today.year, today.month, today.day - daysAgo),
    amount: Money(cents, currency),
    rawLabel: id,
    normalizedLabel: id,
    isPending: isPending,
  );

  List<String> found(
    List<AccountTransaction> transactions, {
    int from = 100_00,
    bool Function(AccountTransaction transaction)? isExpense,
  }) => [
    for (final expense in LargeExpenses.of(
      transactions,
      today: today,
      isExpense: isExpense ?? (_) => true,
    ).from(Money.eur(from)))
      expense.id,
  ];

  test('keeps the booked expenses of the last ninety days', () {
    expect(
      found([
        transaction('first day', -200_00, daysAgo: 90),
        transaction('too old', -200_00, daysAgo: 91),
        transaction('waiting', -200_00, isPending: true),
        transaction('salary', 2000_00),
        transaction('dollars', -200_00, currency: Currency('USD')),
        transaction('savings', -200_00),
      ], isExpense: (transaction) => transaction.id != 'savings'),
      ['first day'],
    );
  });

  test('shows those of at least the amount, the largest first', () {
    final transactions = [
      transaction('b', -500_00),
      transaction('rent', -780_00),
      transaction('a', -500_00),
      transaction('shoes', -99_99),
      transaction('table', -100_00),
    ];
    expect(found(transactions), ['rent', 'a', 'b', 'table']);
    expect(found(transactions, from: 500_00), ['rent', 'a', 'b']);
    expect(found(transactions, from: 1000_00), isEmpty);
  });

  group('suggests', () {
    Money suggestion(int count, int cents) => LargeExpenses.of(
      [for (var i = 0; i < count; i++) transaction('$i', -cents)],
      today: today,
      isExpense: (_) => true,
    ).suggestion;

    test('the lowest amount that tells twice a month at most', () {
      expect(suggestion(0, 0), const Money.eur(100_00));
      expect(suggestion(6, 150_00), const Money.eur(100_00));
      expect(suggestion(7, 150_00), const Money.eur(200_00));
      expect(suggestion(7, 600_00), const Money.eur(1000_00));
    });

    test('the highest one to those who spend a lot', () {
      expect(suggestion(20, 5000_00), const Money.eur(1000_00));
    });
  });

  test('counts and offers amounts in the main currency of the space', () {
    final chf = Currency('CHF');
    final expenses = LargeExpenses.of(
      [
        transaction('euros', -900_00),
        transaction('francs', -300_00, currency: chf),
      ],
      today: today,
      isExpense: (_) => true,
      currency: chf,
    );
    expect(expenses.currency, chf);
    expect(expenses.from(Money(100_00, chf)).map((e) => e.id), ['francs']);
    expect(expenses.choices.first, Money(100_00, chf));
    expect(expenses.suggestion, Money(100_00, chf));
    // A currency without cents: the same amounts, not a hundred times less.
    expect(
      LargeExpenses.of(
        const [],
        today: today,
        isExpense: (_) => true,
        currency: Currency.fromCode('JPY'),
      ).choices.last,
      Money(1000, Currency.fromCode('JPY')),
    );
  });
}
