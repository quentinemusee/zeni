import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// An expense of [cents] in [category].
AccountTransaction expense(
  int cents,
  DateTime day, {
  String category = 'groceries',
  String account = 'a',
  String? id,
}) => AccountTransaction(
  id: id ?? '$category-$day-$cents',
  accountId: account,
  spaceId: 's',
  bookedAt: day,
  amount: Money.eur(-cents),
  rawLabel: '',
  normalizedLabel: '',
  categoryId: category,
);

void main() {
  /// The month of November 2026, unless told otherwise.
  MonthRecap recapOf(
    List<AccountTransaction> transactions, {
    BudgetMonth? month,
    int startDay = 1,
    Map<String, int> Function(AccountTransaction transaction)? spentByCategory,
    Map<String, String> parents = const {},
  }) => MonthRecap.of(
    transactions,
    month: month ?? BudgetMonth(2026, 11),
    startDay: startDay,
    spentByCategory:
        spentByCategory ??
        (transaction) => transaction.categoryId == 'income'
            ? const {}
            : {transaction.categoryId!: -transaction.amount.cents},
    parents: parents,
    uncategorized: 'unsorted',
  );

  /// The first day the bank knows: the month it falls in is not compared.
  final beginning = expense(100, DateTime(2026, 7, 20));

  /// What [category] costs each month from August to October.
  List<AccountTransaction> usually(
    int cents, {
    String category = 'groceries',
  }) => [
    beginning,
    for (final month in [8, 9, 10])
      expense(cents, DateTime(2026, month, 12), category: category),
  ];

  List<(String, int, int)> changesOf(MonthRecap recap) => [
    for (final change in recap.changes)
      (change.categoryId, change.cents, change.usual),
  ];

  test('compares a month with the three before it', () {
    final recap = recapOf([
      ...usually(10000),
      expense(12000, DateTime(2026, 11, 3)),
      expense(4000, DateTime(2026, 11, 30)),
      // Neither the month going on nor an old one.
      expense(99900, DateTime(2026, 12, 2)),
    ]);
    expect(recap.month, BudgetMonth(2026, 11));
    expect(recap.references, [
      BudgetMonth(2026, 10),
      BudgetMonth(2026, 9),
      BudgetMonth(2026, 8),
    ]);
    expect((recap.cents, recap.usual), (16000, 10000));
    expect(recap.difference, 6000);
    expect(changesOf(recap), [('groceries', 16000, 10000)]);
    expect(recap.changes.single.difference, 6000);
  });

  test('follows the months of the space', () {
    final recap = recapOf([
      expense(100, DateTime(2026, 9, 30)),
      expense(7000, DateTime(2026, 11, 24)),
      expense(3000, DateTime(2026, 11, 25)),
      expense(2000, DateTime(2026, 12, 24)),
      expense(9000, DateTime(2026, 12, 25)),
    ], startDay: 25);
    expect(recap.references, [BudgetMonth(2026, 10)]);
    expect((recap.cents, recap.usual), (5000, 7000));
    expect(recap.difference, -2000);
  });

  test('compares with nothing while the history is short', () {
    final recap = recapOf([
      expense(5000, DateTime(2026, 10, 20)),
      expense(90000, DateTime(2026, 11, 3)),
    ]);
    expect(recap.references, isEmpty);
    expect((recap.cents, recap.usual), (90000, 0));
    expect(recap.difference, 0);
    expect(recap.changes, isEmpty);
    expect(recap.unusual, isEmpty);

    // The day the bank begins with says nothing of that whole month.
    final next = recapOf([
      expense(5000, DateTime(2026, 10, 20)),
      expense(30000, DateTime(2026, 11, 3)),
      expense(90000, DateTime(2026, 12, 3)),
    ], month: BudgetMonth(2026, 12));
    expect(next.references, [BudgetMonth(2026, 11)]);
    expect((next.usual, next.difference), (30000, 60000));

    final empty = recapOf(const []);
    expect((empty.cents, empty.difference), (0, 0));
    expect(empty.references, isEmpty);
  });

  test('leaves out the months that miss an account', () {
    final months = usually(10000);
    // A bank added since, with the history it gives.
    final added = [
      expense(100, DateTime(2026, 9, 28), account: 'b'),
      expense(3000, DateTime(2026, 10, 12), account: 'b'),
    ];
    final recap = recapOf([
      ...months,
      ...added,
      expense(10000, DateTime(2026, 11, 3)),
      expense(3000, DateTime(2026, 11, 3), account: 'b'),
    ]);
    expect(recap.references, [BudgetMonth(2026, 10)]);
    expect((recap.usual, recap.difference), (13000, 0));

    // Unless it was not used.
    final without = recapOf([
      ...months,
      ...added,
      expense(10000, DateTime(2026, 11, 3)),
    ]);
    expect(without.references, hasLength(3));
    // Nothing at all was spent: every account counts.
    expect(recapOf([...months, ...added]).references, [BudgetMonth(2026, 10)]);
  });

  test('counts the subcategories as the pages do', () {
    const parents = {'fuel': 'transport', 'bus': 'transport'};
    final separate = recapOf([
      ...usually(3000, category: 'fuel'),
      ...usually(1000, category: 'bus'),
      expense(9000, DateTime(2026, 11, 3), category: 'fuel'),
      expense(3000, DateTime(2026, 11, 3), category: 'bus'),
    ], parents: parents);
    expect(changesOf(separate), [('fuel', 9000, 3000), ('bus', 3000, 1000)]);
    expect(separate.usualByCategory, {
      'fuel': 3000,
      'bus': 1000,
      'transport': 4000,
    });

    // Expenses sorted in the main category: its page counts them all.
    final whole = recapOf([
      ...usually(3000, category: 'fuel'),
      ...usually(1000, category: 'bus'),
      expense(9000, DateTime(2026, 11, 3), category: 'fuel'),
      expense(2000, DateTime(2026, 11, 3), category: 'transport'),
    ], parents: parents);
    expect(changesOf(whole), [('transport', 11000, 4000)]);
  });

  test('counts a month without spending in the average', () {
    final recap = recapOf([
      beginning,
      expense(9000, DateTime(2026, 9, 12)),
      expense(3000, DateTime(2026, 11, 3)),
    ]);
    expect(recap.references, hasLength(3));
    expect(recap.usual, 3000);
    expect(recap.difference, 0);
    expect(recap.changes, isEmpty);
  });

  test('leaves small differences out', () {
    // 5 € at least.
    final small = recapOf([
      ...usually(1000),
      expense(1499, DateTime(2026, 11, 3)),
    ]);
    expect(small.difference, 0);
    expect(small.changes, isEmpty);
    final enough = recapOf([
      ...usually(1000),
      expense(1500, DateTime(2026, 11, 3)),
    ]);
    expect(enough.difference, 500);
    expect(enough.changes, hasLength(1));

    // 2 % of what a month costs, when it is more.
    final large = recapOf([
      ...usually(100000),
      expense(98001, DateTime(2026, 11, 3)),
    ]);
    expect(large.difference, 0);
    expect(large.changes, isEmpty);
    final larger = recapOf([
      ...usually(100000),
      expense(98000, DateTime(2026, 11, 3)),
    ]);
    expect(larger.difference, -2000);
    expect(larger.changes, hasLength(1));
  });

  test('tells the largest changes first, five at most', () {
    final recap = recapOf([
      ...usually(3000, category: 'health'),
      ...usually(1000, category: 'fuel'),
      // One that stopped, and one that began.
      ...usually(5000, category: 'rent'),
      expense(8000, DateTime(2026, 11, 2), category: 'gifts'),
      expense(3700, DateTime(2026, 11, 2), category: 'health'),
      expense(1700, DateTime(2026, 11, 2), category: 'fuel'),
      expense(600, DateTime(2026, 11, 2), category: 'bus'),
      expense(650, DateTime(2026, 11, 2), category: 'books'),
      expense(9000, DateTime(2026, 11, 2), category: 'unsorted'),
    ]);
    // Those that moved as much keep the same order from one day to the next.
    expect(changesOf(recap), [
      ('gifts', 8000, 0),
      ('rent', 0, 5000),
      ('fuel', 1700, 1000),
      ('health', 3700, 3000),
      ('books', 650, 0),
    ]);
    expect(recap.cents, 23650);
  });

  test('counts the refunds and the parts of a transaction', () {
    final recap = recapOf(
      [
        ...usually(4000),
        expense(9000, DateTime(2026, 11, 3), id: 'split'),
        expense(-1000, DateTime(2026, 11, 4)),
        expense(200000, DateTime(2026, 11, 5), category: 'income'),
      ],
      spentByCategory: (transaction) => switch (transaction.id) {
        'split' => const {'groceries': 6000, 'gifts': 3000},
        _ when transaction.categoryId == 'income' => const {},
        _ => {transaction.categoryId!: -transaction.amount.cents},
      },
    );
    expect(recap.cents, 8000);
    expect(changesOf(recap), [('gifts', 3000, 0), ('groceries', 5000, 4000)]);
  });

  group('unusual expenses', () {
    List<String> unusual(List<AccountTransaction> transactions) => [
      for (final transaction in recapOf(transactions).unusual) transaction.id,
    ];

    test('are twice as large as any of their category', () {
      expect(
        unusual([
          ...usually(4000),
          expense(7999, DateTime(2026, 11, 3), id: 'close'),
          expense(8000, DateTime(2026, 11, 4), id: 'twice'),
          expense(2000, DateTime(2026, 11, 5), category: 'gifts', id: 'new'),
          expense(1999, DateTime(2026, 11, 6), category: 'gifts', id: 'small'),
        ]),
        ['twice', 'new'],
      );
    });

    test('weigh something in the month', () {
      final months = usually(100000, category: 'rent');
      expect(
        unusual([
          ...months,
          expense(5000, DateTime(2026, 11, 3), category: 'gifts', id: 'gift'),
          expense(4999, DateTime(2026, 11, 3), category: 'books', id: 'book'),
        ]),
        ['gift'],
      );
    });

    test('are the three largest, in a steady order', () {
      expect(
        unusual([
          beginning,
          for (final (id, cents) in [
            ('d', 3000),
            ('c', 5000),
            ('b', 3000),
            ('a', 3000),
          ])
            expense(cents, DateTime(2026, 11, 3), category: id, id: id),
        ]),
        ['c', 'a', 'b'],
      );
    });
  });
}
