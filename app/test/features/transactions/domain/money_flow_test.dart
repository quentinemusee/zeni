import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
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
