import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/month_shares.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// An expense of [cents] in [category]; a refund when negative.
AccountTransaction expense(int cents, DateTime day, String category) =>
    AccountTransaction(
      id: '$category-$day-$cents',
      accountId: 'a',
      spaceId: 's',
      bookedAt: day,
      amount: Money.eur(-cents),
      rawLabel: '',
      normalizedLabel: '',
      categoryId: category,
    );

void main() {
  MonthShares sharesOf(
    List<AccountTransaction> transactions, {
    int startDay = 1,
    Map<String, String> parents = const {},
  }) => MonthShares.of(
    transactions,
    month: BudgetMonth(2026, 11),
    startDay: startDay,
    spentByCategory: (transaction) => {
      transaction.categoryId!: -transaction.amount.cents,
    },
    parents: parents,
  );

  test('a month without expenses has no share', () {
    final shares = sharesOf([expense(1000, DateTime(2026, 10, 31), 'food')]);
    expect(shares.month, BudgetMonth(2026, 11));
    expect(shares.cents, 0);
    expect(shares.shares, isEmpty);
    expect(MonthShares(month: BudgetMonth(2026, 11)).shares, isEmpty);
  });

  test('the heaviest category comes first, with its part', () {
    final shares = sharesOf([
      expense(2500, DateTime(2026, 11, 2), 'home'),
      expense(5000, DateTime(2026, 11, 3), 'food'),
      expense(2500, DateTime(2026, 11, 30), 'food'),
      expense(9900, DateTime(2026, 12), 'food'),
    ]);
    expect(shares.cents, 10000);
    expect(
      [for (final s in shares.shares) (s.categoryId, s.cents, s.percent)],
      [('food', 7500, 75), ('home', 2500, 25)],
    );
  });

  test('a main category counts its subcategories', () {
    final shares = sharesOf(
      [
        expense(3000, DateTime(2026, 11, 2), 'groceries'),
        expense(1000, DateTime(2026, 11, 3), 'food'),
        expense(4000, DateTime(2026, 11, 4), 'car'),
      ],
      parents: {'groceries': 'food'},
    );
    expect(
      [for (final s in shares.shares) (s.categoryId, s.cents)],
      [('car', 4000), ('food', 4000)],
    );
  });

  test('a category that got back more than it spent weighs nothing', () {
    final shares = sharesOf([
      expense(2000, DateTime(2026, 11, 2), 'food'),
      expense(-5000, DateTime(2026, 11, 3), 'clothes'),
      expense(1000, DateTime(2026, 11, 4), 'gifts'),
      expense(-1000, DateTime(2026, 11, 5), 'gifts'),
    ]);
    expect(shares.cents, 2000);
    expect(shares.shares.single.percent, 100);
  });

  test('the month starts on the day of the space', () {
    final shares = sharesOf([
      expense(1000, DateTime(2026, 11, 4), 'food'),
      expense(3000, DateTime(2026, 11, 5), 'home'),
    ], startDay: 5);
    expect(shares.shares.single.categoryId, 'home');
  });
}
