import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/known_months.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/months_story.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// An expense of [cents] in [category].
AccountTransaction expense(
  int cents,
  DateTime day, {
  String category = 'groceries',
  String account = 'a',
}) => AccountTransaction(
  id: '$category-$account-$day-$cents',
  accountId: account,
  spaceId: 's',
  bookedAt: day,
  amount: Money.eur(-cents),
  rawLabel: '',
  normalizedLabel: '',
  categoryId: category,
);

/// The months from [first] to [last].
List<BudgetMonth> monthsBetween(BudgetMonth first, BudgetMonth last) => [
  for (var month = first; month.compareTo(last) <= 0; month = month.next) month,
];

void main() {
  final december = BudgetMonth(2026, 12);

  /// The months up to December 2026, where the server tells [figures] of
  /// each month: its income, its spending and its savings.
  MonthsStory storyOf(
    List<AccountTransaction> transactions, {
    (int, int, int) Function(BudgetMonth month)? figures,
    Map<String, String> parents = const {},
    int startDay = 1,
  }) => MonthsStory.of(
    summaries: {
      if (figures != null)
        for (final month in monthsBetween(BudgetMonth(2024, 12), december))
          month: switch (figures(month)) {
            (final income, final spent, final saved) => MonthSummary(
              income: Money.eur(income),
              spent: Money.eur(spent),
              saved: Money.eur(saved),
            ),
          },
    },
    transactions: transactions,
    current: december,
    startDay: startDay,
    currency: Currency.eur,
    spentByCategory: (transaction) => transaction.categoryId == 'income'
        ? const {}
        : {transaction.categoryId!: -transaction.amount.cents},
    parents: parents,
    uncategorized: 'unsorted',
  );

  /// An account known since the 20th of the month before [first], that
  /// spends [cents] in [category] each month from [first] on.
  List<AccountTransaction> since(
    BudgetMonth first, {
    int cents = 10000,
    String category = 'groceries',
    String account = 'a',
    BudgetMonth? until,
  }) => [
    expense(
      100,
      DateTime(first.year, first.month - 1, 20),
      category: 'income',
      account: account,
    ),
    for (final month in monthsBetween(first, until ?? december))
      expense(
        cents,
        DateTime(month.year, month.month, 12),
        category: category,
        account: account,
      ),
  ];

  List<BudgetMonth> monthsOf(List<MonthFigures> figures) => [
    for (final month in figures) month.month,
  ];

  group('the months', () {
    test('go two years back, and only whole ones count', () {
      final story = storyOf(since(BudgetMonth(2024, 6)));
      expect(story.months, hasLength(25));
      expect(story.months.first.month, BudgetMonth(2024, 12));
      expect(story.months.last.month, december);
      // The month going on shows, and counts for nothing.
      expect(story.months.last.whole, isFalse);
      expect(story.whole, hasLength(24));
      expect(
        monthsOf(story.period),
        monthsBetween(BudgetMonth(2025, 12), BudgetMonth(2026, 11)),
      );
      expect(story.isEnough, isTrue);
      expect(story.isShort, isFalse);
      expect(story.currency, Currency.eur);
    });

    test('start with the one the accounts are known from', () {
      final story = storyOf(since(BudgetMonth(2026, 9)));
      expect(
        monthsOf(story.months),
        monthsBetween(BudgetMonth(2026, 8), december),
      );
      // The bank gave August from the 20th on.
      expect(story.months.first.whole, isFalse);
      expect(story.knownSince, BudgetMonth(2026, 8));
      expect(
        monthsOf(story.whole),
        monthsBetween(BudgetMonth(2026, 9), BudgetMonth(2026, 11)),
      );
      expect(story.isEnough, isTrue);
      expect(story.isShort, isTrue);
    });

    test('are too few under three whole ones', () {
      final story = storyOf(since(BudgetMonth(2026, 10)));
      expect(story.whole, hasLength(2));
      expect(story.isEnough, isFalse);
      expect(story.trend(MonthsSubject.spent), isNull);
    });

    test('are only the current one without any transaction', () {
      final story = storyOf(const [], figures: (_) => (100, 200, 300));
      expect(monthsOf(story.months), [december]);
      expect(story.knownSince, isNull);
      expect(story.isEnough, isFalse);
      expect(story.usual(MonthsSubject.spent), 0);
      expect(story.left, isNull);
      expect(story.changes, isEmpty);
      expect(story.shares, isEmpty);
    });

    test('follow the day the budget months start on', () {
      final story = storyOf([
        // In the budget month of August, which starts on the 25th.
        expense(100, DateTime(2026, 9, 24)),
        expense(100, DateTime(2026, 12, 25)),
      ], startDay: 25);
      expect(story.knownSince, BudgetMonth(2026, 8));
    });

    test('do not wait for a new account that pays for next to nothing', () {
      final story = storyOf([
        ...since(BudgetMonth(2025, 6)),
        ...since(BudgetMonth(2026, 10), account: 'b', cents: 400),
      ]);
      expect(story.knownSince, BudgetMonth(2025, 5));
      expect(story.isEnough, isTrue);
      expect(story.waitsFor, isNull);
    });

    test('count the accounts that weigh something together', () {
      expect(accountsThatWeigh(const {}), isEmpty);
      // The largest one always does.
      expect(accountsThatWeigh({'a': 100}), {'a'});
      expect(accountsThatWeigh({'a': 100000, 'b': 1900}), {'a'});
      // 19 € each is under 2 % of the month; the two are over.
      expect(accountsThatWeigh({'a': 100000, 'b': 1900, 'c': 1900}), {
        'a',
        'c',
      });
      expect(accountsThatWeigh({'a': 1000, 'b': 1000}), {'a', 'b'});
      // A refund weighs as much as an expense.
      expect(accountsThatWeigh({'a': 100000, 'b': -30000}), {'a', 'b'});
      // Over three months, 57 € is 19 € a month.
      expect(accountsThatWeigh({'a': 300000, 'b': 5700}, months: 3), {'a'});
    });

    test('wait for an account added since, when it is in use', () {
      final old = since(BudgetMonth(2025, 6));
      // An account that came in October, with its history from September.
      final added = since(BudgetMonth(2026, 10), account: 'b');
      expect(storyOf([...old, ...added]).knownSince, BudgetMonth(2026, 9));
      expect(storyOf([...old, ...added]).isEnough, isFalse);
      expect(storyOf([...old, ...added]).waitsFor, 'b');
      // The newest one is the one to wait for.
      final last = since(BudgetMonth(2026, 11), account: 'c');
      expect(storyOf([...old, ...added, ...last]).waitsFor, 'c');
      expect(storyOf([...old, ...last, ...added]).waitsFor, 'c');
      // Alone, the history is what is short.
      expect(storyOf(added).waitsFor, isNull);
      expect(storyOf(old).waitsFor, isNull);
      // One that only receives money says nothing about the spending.
      final savings = since(
        BudgetMonth(2026, 10),
        category: 'income',
        account: 'b',
      );
      expect(storyOf([...old, ...savings]).knownSince, BudgetMonth(2025, 5));
    });
  });

  group('what a month is worth', () {
    test('is the average of the last twelve whole months', () {
      final story = storyOf(
        since(BudgetMonth(2024, 6)),
        figures: (month) => switch (month.year) {
          // Too old to count.
          2024 => (900000, 900000, 900000),
          2025 when month.month < 12 => (900000, 900000, 900000),
          // Not over.
          2026 when month.month == 12 => (5, 5, 5),
          _ => (300000 + month.month, 200000, month.month.isEven ? 100 : -50),
        },
      );
      expect(story.usual(MonthsSubject.spent), 200000);
      // 300 006.5 on average: rounded as the recap rounds.
      expect(story.usual(MonthsSubject.income), 300007);
      expect(story.usual(MonthsSubject.saved), 25);
      expect(story.left, 100007);
      expect(story.monthsWithLeft, 12);
      final figures = story.months.last;
      expect(
        [for (final subject in MonthsSubject.values) figures.of(subject)],
        [5, 5, 5],
      );
      expect(figures.left, 0);
    });

    test('tells in how many months something was left', () {
      final story = storyOf(
        since(BudgetMonth(2024, 6)),
        figures: (month) => (200000, month.month <= 3 ? 260000 : 190000, 0),
      );
      expect(story.left, -7500);
      expect(story.monthsWithLeft, 9);
    });

    test('says nothing of what is left when nothing came in', () {
      final story = storyOf(
        since(BudgetMonth(2024, 6)),
        figures: (_) => (0, 100000, 0),
      );
      expect(story.left, isNull);
      expect(story.monthsWithLeft, 0);
    });
  });

  group('the trend', () {
    test('compares the last three months with those of a year ago', () {
      final story = storyOf(
        since(BudgetMonth(2024, 6)),
        figures: (month) => switch ((month.year, month.month)) {
          (2026, 9 || 10 || 11) => (300000, 214000, 20000),
          (2025, 9 || 10 || 11) => (300000, 200000, 30000),
          _ => (300000, 500000, 0),
        },
      );
      expect(story.base, TrendBase.yearAgo);
      final spent = story.trend(MonthsSubject.spent)!;
      expect(
        (spent.base, spent.cents, spent.before),
        (TrendBase.yearAgo, 214000, 200000),
      );
      expect(spent.difference, 14000);
      expect(story.trend(MonthsSubject.saved)!.difference, -10000);
      // Not worth telling.
      expect(story.trend(MonthsSubject.income)!.difference, 0);
    });

    test('compares with the three months before when a year is not known', () {
      final story = storyOf(
        since(BudgetMonth(2026, 4)),
        figures: (month) => month.month >= 9 ? (0, 90000, 0) : (0, 100000, 0),
      );
      expect(story.base, TrendBase.monthsBefore);
      final trend = story.trend(MonthsSubject.spent)!;
      expect(
        (trend.cents, trend.before, trend.difference),
        (90000, 100000, -10000),
      );
    });

    test('keeps quiet under six whole months', () {
      final story = storyOf(since(BudgetMonth(2026, 7)));
      expect(story.whole, hasLength(5));
      expect(story.base, isNull);
      expect(story.trend(MonthsSubject.spent), isNull);
      expect(story.changes, isEmpty);
      // What a month is made of still shows.
      expect(story.shares.single.categoryId, 'groceries');
    });

    test('is silent under five euros or two percents', () {
      MonthsTrend trend(int cents, int before) =>
          MonthsTrend(base: TrendBase.yearAgo, cents: cents, before: before);
      expect(trend(10499, 10000).difference, 0);
      expect(trend(10500, 10000).difference, 500);
      expect(trend(101999, 100000).difference, 0);
      expect(trend(98000, 100000).difference, -2000);
      // Savings that were taken from.
      expect(trend(-100000, -101000).difference, 0);
      expect(trend(0, -100000).difference, 100000);
    });
  });

  group('the categories', () {
    List<(String, int, int)> changesOf(MonthsStory story) => [
      for (final change in story.changes)
        (change.categoryId, change.cents, change.usual),
    ];

    test('that changed are told from the largest difference', () {
      final autumn = BudgetMonth(2026, 9);
      final story = storyOf(
        [
          ...since(BudgetMonth(2026, 4), until: BudgetMonth(2026, 8)),
          ...since(autumn, cents: 16000),
          ...since(autumn, cents: 9000, category: 'bakery'),
          ...since(autumn, cents: 4000, category: 'fuel'),
          ...since(autumn, cents: 4000, category: 'car'),
          ...since(autumn, cents: 99900, category: 'unsorted'),
          // Too small to tell.
          ...since(autumn, cents: 499, category: 'stamps'),
          ...since(
            BudgetMonth(2026, 6),
            cents: 5000,
            category: 'sport',
            until: BudgetMonth(2026, 8),
          ),
          // Neither the month going on nor the months to come.
          expense(77700, DateTime(2027, 1, 3), category: 'travel'),
          expense(77700, DateTime(2026, 12, 3), category: 'travel'),
        ],
        parents: const {'bakery': 'groceries', 'fuel': 'car'},
      );
      expect(story.base, TrendBase.monthsBefore);
      expect(changesOf(story), [
        ('groceries', 25000, 10000),
        ('car', 8000, 0),
        ('sport', 0, 5000),
      ]);
    });

    test('that changed are five at most, by name when equal', () {
      final autumn = BudgetMonth(2026, 9);
      final story = storyOf([
        ...since(BudgetMonth(2026, 4), until: BudgetMonth(2026, 8)),
        for (final category in ['f', 'e', 'd', 'c', 'b', 'a'])
          ...since(autumn, cents: 3000, category: category),
      ]);
      expect(
        [for (final change in story.changes) change.categoryId],
        ['groceries', 'a', 'b', 'c', 'd'],
      );
    });

    test('that weigh the most are told with their share', () {
      final story = storyOf(
        [
          ...since(BudgetMonth(2025, 6), cents: 50000),
          ...since(BudgetMonth(2025, 6), category: 'bakery'),
          ...since(BudgetMonth(2025, 6), cents: 30000, category: 'rent'),
          ...since(BudgetMonth(2025, 6), category: 'unsorted'),
          // A category that only gets refunds weighs nothing.
          ...since(BudgetMonth(2025, 6), cents: -100, category: 'refunds'),
          // Half of the year only.
          ...since(BudgetMonth(2026, 6), cents: 20000, category: 'sport'),
        ],
        parents: const {'bakery': 'groceries'},
      );
      expect(
        [
          for (final share in story.shares)
            (share.categoryId, share.cents, share.percent),
        ],
        [('groceries', 60000, 55), ('rent', 30000, 27), ('sport', 10000, 9)],
      );
    });

    test('that weigh the most are five at most, by name when equal', () {
      final story = storyOf([
        for (final category in ['f', 'e', 'd', 'c', 'b', 'a'])
          ...since(BudgetMonth(2026, 7), category: category),
      ]);
      expect(
        [for (final share in story.shares) share.categoryId],
        ['a', 'b', 'c', 'd', 'e'],
      );
      expect(story.shares.first.percent, 17);
    });

    test('have no share of a spending that refunds cancel', () {
      final story = storyOf([
        ...since(BudgetMonth(2026, 7)),
        ...since(BudgetMonth(2026, 7), cents: -10000, category: 'refunds'),
      ]);
      expect(story.shares, isEmpty);
    });
  });

  group('the months known whole', () {
    test('start after the first one of the accounts in use', () {
      final firsts = firstMonths([
        expense(100, DateTime(2026, 5, 20)),
        expense(100, DateTime(2026, 3, 2)),
        expense(100, DateTime(2026, 4, 2)),
        expense(100, DateTime(2026, 9, 2), account: 'b'),
      ], startDay: 1);
      expect(firsts, {'a': BudgetMonth(2026, 3), 'b': BudgetMonth(2026, 9)});
      expect(wholeFrom(firsts), BudgetMonth(2026, 10));
      expect(wholeFrom(firsts, {'a'}), BudgetMonth(2026, 4));
      expect(wholeFrom(const {}), isNull);
    });

    test('differ by five euros or two percents at least', () {
      expect(leastDifference(0), 500);
      expect(leastDifference(100000), 2000);
      expect(leastDifference(-100000), 2000);
    });
  });
}
