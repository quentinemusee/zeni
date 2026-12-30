import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/spending_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/money_flow.dart';
import 'package:zeni/features/transactions/domain/entities/spending_rules.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';

AccountTransaction transaction(
  int cents, {
  String id = 't',
  DateTime? bookedAt,
  bool transfer = false,
  Currency currency = Currency.eur,
  String? category,
}) => AccountTransaction(
  id: id,
  accountId: 'a',
  spaceId: 's',
  bookedAt: bookedAt ?? DateTime(2026, 12, 5),
  amount: Money(cents, currency),
  rawLabel: '',
  normalizedLabel: '',
  isTransfer: transfer,
  categoryId: category,
);

void main() {
  group('MoneyFlow', () {
    final moves = [
      transaction(200000),
      transaction(-3000),
      transaction(-2000),
      transaction(-10000, transfer: true),
      transaction(-900, currency: Currency('USD')),
    ];

    test('leaves transfers and other currencies out', () {
      final flow = MoneyFlow.of(moves);
      expect(flow.incoming, const Money.eur(200000));
      expect(flow.outgoing, const Money.eur(5000));
      expect(flow.net, const Money.eur(195000));
      expect(flow.isZero, isFalse);
      expect(MoneyFlow.of(const []).isZero, isTrue);
    });

    test('sums one currency: the main one, or that of the list', () {
      final usd = Currency('USD');
      final dollars = MoneyFlow.of(moves, main: usd);
      expect(dollars.outgoing, Money(900, usd));
      expect(dollars.incoming, Money.zero(usd));
      // Nothing in the main one, as on an account in another currency.
      final chf = Currency('CHF');
      expect(
        MoneyFlow.of([transaction(-900, currency: usd)], main: chf).outgoing,
        Money(900, usd),
      );
      expect(MoneyFlow.of(const [], main: chf).net, Money.zero(chf));
    });

    test('gives one flow per currency, the main one first', () {
      final chf = Currency('CHF');
      final usd = Currency('USD');
      final mixed = [
        transaction(-900, currency: usd),
        transaction(-300, currency: chf),
        transaction(700, currency: chf),
        transaction(-1000),
        transaction(-50, currency: Currency('GBP'), transfer: true),
      ];
      expect(
        [
          for (final flow in MoneyFlow.each(mixed, main: Currency.eur))
            (flow.incoming, flow.outgoing),
        ],
        [
          (const Money.eur(0), const Money.eur(1000)),
          (Money(700, chf), Money(300, chf)),
          (Money.zero(usd), Money(900, usd)),
        ],
      );
      // Nothing moved: one empty flow, in the currency of the list.
      expect(MoneyFlow.each(const [], main: chf).single.net, Money.zero(chf));
      expect(
        MoneyFlow.each([
          transaction(-50, currency: usd, transfer: true),
        ], main: chf).single.net,
        Money.zero(usd),
      );
    });

    test('counts transfers for a single account', () {
      expect(
        MoneyFlow.of(moves, transfers: true).outgoing,
        const Money.eur(15000),
      );
    });
  });

  group('MonthFlow', () {
    test('lists the months since the first transaction', () {
      final series = MonthFlow.series(
        [
          transaction(-1000, bookedAt: DateTime(2026, 9, 26)),
          transaction(-2000, bookedAt: DateTime(2026, 11, 24)),
          transaction(-4000, bookedAt: DateTime(2026, 11, 25)),
          transaction(-500, bookedAt: DateTime(2026, 11, 25), transfer: true),
        ],
        last: BudgetMonth(2026, 11),
        startDay: 25,
      );
      expect(
        [for (final month in series) (month.month, month.flow.outgoing.cents)],
        [
          (BudgetMonth(2026, 9), 1000),
          (BudgetMonth(2026, 10), 2000),
          (BudgetMonth(2026, 11), 4000),
        ],
      );
    });

    test('compares the months in one currency', () {
      final chf = Currency('CHF');
      List<Money> spent(Currency main) => [
        for (final month in MonthFlow.series(
          [
            transaction(-1000, bookedAt: DateTime(2026, 11, 5)),
            transaction(-9000, bookedAt: DateTime(2026, 12, 5), currency: chf),
          ],
          last: BudgetMonth(2026, 12),
          startDay: 1,
          main: main,
        ))
          month.flow.outgoing,
      ];
      expect(spent(Currency.eur), const [Money.eur(1000), Money.eur(0)]);
      expect(spent(chf), [Money.zero(chf), Money(9000, chf)]);
      // Neither is the main one: that of the first transaction.
      expect(spent(Currency('USD')), const [Money.eur(1000), Money.eur(0)]);
    });

    test('tells what the months leave out', () {
      final chf = Currency('CHF');
      final usd = Currency('USD');
      final all = [
        transaction(-1000, bookedAt: DateTime(2026, 11, 5)),
        transaction(-2000, bookedAt: DateTime(2026, 12, 5), currency: usd),
        transaction(900, bookedAt: DateTime(2026, 12, 6), currency: chf),
        // Before the months shown, or only moved.
        transaction(-7000, bookedAt: DateTime(2026, 10, 5), currency: chf),
        transaction(
          -50,
          bookedAt: DateTime(2026, 12, 5),
          currency: Currency('GBP'),
          transfer: true,
        ),
      ];
      List<MoneyFlow> leftOut(Iterable<AccountTransaction> transactions) =>
          MonthFlow.leftOut(
            MonthFlow.series(
              transactions,
              last: BudgetMonth(2026, 12),
              startDay: 1,
              count: 2,
            ),
            transactions,
            startDay: 1,
          );
      expect(
        [for (final flow in leftOut(all)) (flow.incoming, flow.outgoing)],
        [
          (Money(900, chf), Money.zero(chf)),
          (Money.zero(usd), Money(2000, usd)),
        ],
      );
      expect(leftOut(all.take(1)), isEmpty);
      expect(leftOut(const []), isEmpty);
    });

    test('keeps the latest months, and nothing without transactions', () {
      final series = MonthFlow.series(
        [transaction(-1000, bookedAt: DateTime(2025, 1, 5), transfer: true)],
        last: BudgetMonth(2026, 12),
        startDay: 1,
        count: 3,
        transfers: true,
      );
      expect(
        [for (final month in series) month.month],
        [BudgetMonth(2026, 10), BudgetMonth(2026, 11), BudgetMonth(2026, 12)],
      );
      expect(
        MonthFlow.series(const [], last: BudgetMonth(2026, 12), startDay: 1),
        isEmpty,
      );
    });
  });

  group('SpendingMonth', () {
    List<SpendingMonth> series(
      List<AccountTransaction> transactions, {
      int count = 12,
    }) => SpendingMonth.series(
      transactions,
      spentCents: (transaction) =>
          transaction.isTransfer ? 0 : -transaction.amount.cents,
      last: BudgetMonth(2026, 12),
      startDay: 25,
      count: count,
    );

    test('tells what each month is made of, refunds deducted', () {
      final months = series([
        transaction(-1000, id: 'a', bookedAt: DateTime(2026, 12, 25)),
        transaction(300, id: 'b', bookedAt: DateTime(2027, 1, 3)),
        transaction(-9000, id: 'c', bookedAt: DateTime(2027), transfer: true),
        transaction(-2000, id: 'd', bookedAt: DateTime(2026, 10, 25)),
      ]);
      expect(
        [for (final month in months) (month.month, month.cents)],
        [
          (BudgetMonth(2026, 10), 2000),
          (BudgetMonth(2026, 11), 0),
          (BudgetMonth(2026, 12), 700),
        ],
      );
      expect([for (final t in months.last.transactions) t.id], ['a', 'b']);
      expect(months[1].transactions, isEmpty);
    });

    test('keeps the latest months, and always the last one', () {
      final months = series([
        transaction(-1000, bookedAt: DateTime(2024, 3)),
      ], count: 2);
      expect(
        [for (final month in months) (month.month, month.cents)],
        [(BudgetMonth(2026, 11), 0), (BudgetMonth(2026, 12), 0)],
      );
      expect(series(const []).single.cents, 0);
    });

    test('tells what a whole month usually costs', () {
      final months = series([
        transaction(-90000, bookedAt: DateTime(2026, 8, 26)),
        transaction(-1000, bookedAt: DateTime(2026, 9, 26)),
        transaction(-2000, bookedAt: DateTime(2026, 10, 26)),
        transaction(-3001, bookedAt: DateTime(2026, 11, 26)),
        transaction(-50000, bookedAt: DateTime(2026, 12, 26)),
      ]);
      expect(SpendingMonth.usual(months), 2000);
      expect(SpendingMonth.usual(months, count: 1), 3001);
      expect(SpendingMonth.usual(months, count: 12), 24000);
      // The month going on alone says nothing.
      expect(SpendingMonth.usual(series(const [])), isNull);
      expect(
        SpendingMonth.usual(
          series([transaction(-1, bookedAt: DateTime(2026, 6))], count: 2),
        ),
        isNull,
      );
    });
  });

  group('SpendingRules', () {
    Category category(
      String id, {
      CategorySystemKind? kind,
      String? parent,
      String space = 's',
    }) => Category(id: id, spaceId: space, parentId: parent, systemKind: kind);
    final rules = SpendingRules(
      spaceId: 's',
      categories: {
        for (final item in [
          category('income', kind: CategorySystemKind.income),
          category('savings', kind: CategorySystemKind.savings),
          category('transfer', kind: CategorySystemKind.transfer),
          category('unsorted', kind: CategorySystemKind.uncategorized),
          category('food'),
          category('groceries', parent: 'food'),
          category('home', space: 'other'),
        ])
          item.id: item,
      },
      splits: const {
        'split': [
          TransactionSplit(
            id: '1',
            transactionId: 'split',
            categoryId: 'groceries',
            amount: Money.eur(-700),
          ),
          TransactionSplit(
            id: '2',
            transactionId: 'split',
            categoryId: 'home',
            amount: Money.eur(-300),
          ),
        ],
        'whole': [],
      },
      provisioned: const {'insurance'},
    );

    test('counts like the server', () {
      int spent(String? id, int cents) =>
          rules.spentCents(transaction(cents, category: id));
      expect(spent('groceries', -1000), 1000);
      expect(spent('groceries', 1000), -1000);
      expect(spent('unsorted', -1000), 1000);
      expect(spent('unsorted', 1000), 0);
      expect(spent('income', -1000), 0);
      expect(spent('savings', -1000), 0);
      expect(spent('transfer', -1000), 0);
      expect(spent('home', -1000), 0);
      expect(spent(null, -1000), 0);
    });

    test('counts the parts of the space only', () {
      expect(rules.spentCents(transaction(-1000, id: 'split')), 700);
      expect(
        rules.spentCents(transaction(-900, id: 'whole', category: 'food')),
        900,
      );
    });

    test('leaves out what a provision pays', () {
      expect(
        rules.spentCents(transaction(-900, id: 'insurance', category: 'food')),
        0,
      );
    });

    test('tells which categories the money went to', () {
      Map<String, int> spent(int cents, {String id = 't', String? category}) =>
          rules.spentByCategory(transaction(cents, id: id, category: category));
      expect(spent(-1000, category: 'groceries'), {'groceries': 1000});
      expect(spent(1000, category: 'groceries'), {'groceries': -1000});
      // The parts of the space only.
      expect(spent(-1000, id: 'split'), {'groceries': 700});
      expect(spent(-900, id: 'whole', category: 'food'), {'food': 900});
      expect(spent(-900, id: 'insurance', category: 'food'), isEmpty);
      expect(spent(-1000, category: 'savings'), isEmpty);
      expect(spent(-1000), isEmpty);
    });

    test('adds up the parts of a same category', () {
      final rules = SpendingRules(
        spaceId: 's',
        categories: {'food': category('food')},
        splits: {
          'split': [
            for (final cents in [-700, -200])
              TransactionSplit(
                id: '$cents',
                transactionId: 'split',
                categoryId: 'food',
                amount: Money.eur(cents),
              ),
          ],
        },
      );
      expect(rules.spentByCategory(transaction(-900, id: 'split')), {
        'food': 900,
      });
    });

    test('narrows to a category and its subcategories', () {
      int spent(String wanted, String id) => rules.spentCents(
        transaction(-1000, category: id),
        categoryId: wanted,
      );
      expect(spent('food', 'groceries'), 1000);
      expect(spent('food', 'food'), 1000);
      expect(spent('groceries', 'food'), 0);
    });
  });
}
