import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_day.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/domain/usecases/split_transaction.dart';

class MockTransactionsRepository extends Mock implements TransactionsRepository;

AccountTransaction transaction(
  String id, {
  DateTime? bookedAt,
  int cents = -1000,
  String label = 'CB CAFE',
  String? counterparty,
  String accountId = 'a1',
  String? categoryId,
  bool pending = false,
  int splitCount = 1,
}) => AccountTransaction(
  id: id,
  accountId: accountId,
  spaceId: 's1',
  bookedAt: bookedAt ?? DateTime(2026, 12),
  amount: Money.eur(cents),
  rawLabel: label,
  normalizedLabel: label.toUpperCase(),
  counterparty: counterparty,
  isPending: pending,
  splitCount: splitCount,
  categoryId: categoryId,
);

void main() {
  group('Category', () {
    const food = Category(
      id: 'c1',
      spaceId: 's1',
      nameKey: 'food',
      icon: 'restaurant',
      color: '#FF0000',
      position: 2,
    );

    test('knows what it is', () {
      expect(food.isSystem, isFalse);
      expect(food.isDefault, isTrue);
      expect(food.isTopLevel, isTrue);
      const income = Category(
        id: 'c0',
        spaceId: 's1',
        name: 'Pay',
        parentId: 'p',
        systemKind: CategorySystemKind.income,
      );
      expect(income.isSystem, isTrue);
      expect(income.isDefault, isFalse);
      expect(income.isTopLevel, isFalse);
      expect(income.toString(), 'Category(c0, Pay)');
      expect(food.toString(), 'Category(c1, food)');
    });

    test('has value semantics', () {
      const same = Category(
        id: 'c1',
        spaceId: 's1',
        nameKey: 'food',
        icon: 'restaurant',
        color: '#FF0000',
        position: 2,
      );
      expect(food, same);
      expect(food.hashCode, same.hashCode);
      expect(food == const Category(id: 'c1', spaceId: 's1'), isFalse);
    });
  });

  group('CategoryTree', () {
    const top2 = Category(id: 'b', spaceId: 's1', position: 1);
    const top1 = Category(id: 'a', spaceId: 's1', position: 1);
    const first = Category(id: 'z', spaceId: 's1');
    const child = Category(id: 'c', spaceId: 's1', parentId: 'a');
    const hiddenChild = Category(
      id: 'd',
      spaceId: 's1',
      parentId: 'a',
      hidden: true,
    );
    const orphan = Category(id: 'e', spaceId: 's1', parentId: 'gone');

    test('orders two levels and leaves hidden ones out', () {
      final tree = CategoryTree(const [
        top2,
        child,
        hiddenChild,
        top1,
        first,
        orphan,
      ]);
      expect(
        [for (final node in tree.nodes) node.category.id],
        ['z', 'a', 'b'],
      );
      expect(tree.nodes[1].children, [child]);
      expect([for (final c in tree.flattened) c.id], ['z', 'a', 'c', 'b']);
    });

    test('can include hidden ones', () {
      final tree = CategoryTree(const [
        top1,
        child,
        hiddenChild,
      ], includeHidden: true);
      expect(tree.nodes.single.children, [child, hiddenChild]);
    });
  });

  group('AccountTransaction', () {
    test('knows whether it is split', () {
      expect(transaction('t1').isSplit, isFalse);
      expect(transaction('t1', splitCount: 2).isSplit, isTrue);
    });

    test('has value semantics', () {
      expect(transaction('t1'), transaction('t1'));
      expect(transaction('t1').hashCode, transaction('t1').hashCode);
      expect(transaction('t1') == transaction('t2'), isFalse);
      expect(transaction('t1').toString(), contains('CB CAFE'));
    });
  });

  test('TransactionSplit and CategorizationRule have value semantics', () {
    const split = TransactionSplit(
      id: 'x',
      transactionId: 't1',
      categoryId: 'c1',
      amount: Money.eur(-500),
    );
    const sameSplit = TransactionSplit(
      id: 'x',
      transactionId: 't1',
      categoryId: 'c1',
      amount: Money.eur(-500),
    );
    expect(split, sameSplit);
    expect(split.hashCode, sameSplit.hashCode);
    expect(split == Object(), isFalse);

    const rule = CategorizationRule(
      id: 'r1',
      spaceId: 's1',
      matchKind: RuleMatchKind.exact,
      pattern: 'CB CAFE',
      categoryId: 'c1',
      hits: 2,
    );
    const sameRule = CategorizationRule(
      id: 'r1',
      spaceId: 's1',
      matchKind: RuleMatchKind.exact,
      pattern: 'CB CAFE',
      categoryId: 'c1',
      hits: 2,
    );
    expect(rule, sameRule);
    expect(rule.hashCode, sameRule.hashCode);
    expect(rule == Object(), isFalse);
  });

  group('SplitDraft', () {
    const total = Money.eur(-12000);

    test('tracks what is left', () {
      const draft = SplitDraft(total, [
        SplitPart(categoryId: 'c1', amount: Money.eur(-8000)),
      ]);
      expect(draft.remaining, const Money.eur(-4000));
      expect(draft.isValid, isFalse);
    });

    test('is valid once two parts with categories add up', () {
      const draft = SplitDraft(total, [
        SplitPart(categoryId: 'c1', amount: Money.eur(-8000)),
        SplitPart(categoryId: 'c2', amount: Money.eur(-4000)),
      ]);
      expect(draft.isValid, isTrue);
    });

    test('needs categories, non-zero parts and the right sign', () {
      expect(
        const SplitDraft(total, [
          SplitPart(categoryId: 'c1', amount: Money.eur(-12000)),
          SplitPart(amount: Money.eur(0)),
        ]).isValid,
        isFalse,
      );
      expect(
        const SplitDraft(total, [
          SplitPart(categoryId: 'c1', amount: Money.eur(-13000)),
          SplitPart(categoryId: 'c2', amount: Money.eur(1000)),
        ]).isValid,
        isFalse,
      );
      expect(
        const SplitDraft(total, [
          SplitPart(amount: Money.eur(-6000)),
          SplitPart(categoryId: 'c2', amount: Money.eur(-6000)),
        ]).isValid,
        isFalse,
      );
    });

    test('parts have value semantics', () {
      const part = SplitPart(categoryId: 'c1', amount: Money.eur(-1));
      expect(part, const SplitPart(categoryId: 'c1', amount: Money.eur(-1)));
      expect(
        part.hashCode,
        const SplitPart(categoryId: 'c1', amount: Money.eur(-1)).hashCode,
      );
    });
  });

  test('TransactionDay groups by day, most recent first, pending first', () {
    final days = TransactionDay.group([
      transaction('b', bookedAt: DateTime(2026, 12, 1, 10)),
      transaction('a', bookedAt: DateTime(2026, 12)),
      transaction('c', bookedAt: DateTime(2026, 12, 3)),
      transaction('d', bookedAt: DateTime(2026, 12), pending: true),
    ]);
    expect(
      [for (final day in days) day.date],
      [DateTime(2026, 12, 3), DateTime(2026, 12)],
    );
    expect([for (final t in days[1].transactions) t.id], ['d', 'a', 'b']);
  });

  group('TransactionFilter', () {
    test('shows everything by default', () {
      expect(const TransactionFilter().matches(transaction('t1')), isTrue);
    });

    test('filters by account, uncategorized category and text', () {
      final tx = transaction(
        't1',
        label: 'Prélèvement EDF',
        counterparty: 'Électricité de France',
        categoryId: 'u',
      );
      expect(const TransactionFilter(accountIds: {'a2'}).matches(tx), isFalse);
      expect(
        const TransactionFilter(accountIds: {'a2', 'a1'}).matches(tx),
        isTrue,
      );
      expect(
        const TransactionFilter(uncategorizedId: 'x').matches(tx),
        isFalse,
      );
      expect(const TransactionFilter(uncategorizedId: 'u').matches(tx), isTrue);
      expect(const TransactionFilter(query: ' prelev ').matches(tx), isTrue);
      expect(const TransactionFilter(query: 'electricite').matches(tx), isTrue);
      expect(const TransactionFilter(query: 'gaz').matches(tx), isFalse);
      expect(
        const TransactionFilter(query: 'gaz').matches(transaction('t2')),
        isFalse,
      );
    });
  });

  group('TransactionPeriod', () {
    TransactionPeriod period(int year, int month, PeriodSpan span) =>
        TransactionPeriod.containing(
          BudgetMonth(year, month),
          span,
          startDay: 25,
        );

    test('aligns spans on the calendar', () {
      expect(period(2026, 12, PeriodSpan.month).first, BudgetMonth(2026, 12));
      expect(
        period(2026, 12, PeriodSpan.twoMonths).first,
        BudgetMonth(2026, 11),
      );
      expect(period(2026, 5, PeriodSpan.quarter).first, BudgetMonth(2026, 4));
      expect(period(2026, 5, PeriodSpan.quarter).last, BudgetMonth(2026, 6));
      expect(period(2026, 12, PeriodSpan.semester).first, BudgetMonth(2026, 7));
      expect(period(2026, 12, PeriodSpan.year).last, BudgetMonth(2026, 12));
    });

    test('moves by whole periods across years', () {
      final quarter = period(2026, 2, PeriodSpan.quarter);
      expect(quarter.shifted(-1).first, BudgetMonth(2025, 10));
      expect(quarter.shifted(4).first, BudgetMonth(2027, 1));
      expect(quarter.shifted(0), quarter);
      expect(quarter.shifted(0).hashCode, quarter.hashCode);
      expect(quarter, isNot(period(2026, 2, PeriodSpan.month)));
      expect(quarter.toString(), contains('quarter'));
    });

    test('holds the days of its budget months', () {
      final december = period(2026, 12, PeriodSpan.month);
      expect(december.containsDay(DateTime(2026, 12, 25)), isTrue);
      expect(december.containsDay(DateTime(2027, 1, 24)), isTrue);
      expect(december.containsDay(DateTime(2026, 12, 24)), isFalse);
      expect(december.containsDay(DateTime(2027, 1, 25)), isFalse);
      expect(december.contains(BudgetMonth(2026, 11)), isFalse);
    });

    test('filters transactions', () {
      final december = period(2026, 12, PeriodSpan.month);
      final filter = const TransactionFilter(query: 'cafe')
          .copyWith(period: december);
      expect(filter.query, 'cafe');
      expect(
        filter.matches(transaction('t1', bookedAt: DateTime(2026, 12, 26))),
        isTrue,
      );
      expect(
        filter.matches(transaction('t2', bookedAt: DateTime(2026, 12, 2))),
        isFalse,
      );
      final everyDate = filter.copyWith(
        period: null,
        query: '',
        accountIds: {'a1'},
      );
      expect(everyDate.period, isNull);
      expect(everyDate.accountIds, {'a1'});
      expect(
        everyDate.matches(transaction('t3', bookedAt: DateTime(2020))),
        isTrue,
      );
    });
  });

  group('SplitTransaction', () {
    late MockTransactionsRepository repository;

    setUp(() => repository = MockTransactionsRepository());

    test('refuses a draft that does not add up', () async {
      final result = await SplitTransaction(repository)(
        't1',
        const SplitDraft(Money.eur(-100), []),
      );
      expect(result, isA<Err<void, Failure>>());
      verifyNever(() => repository.split(any(), any()));
    });

    test('saves a valid draft', () async {
      when(() => repository.split(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      final result = await SplitTransaction(repository)(
        't1',
        const SplitDraft(Money.eur(-100), [
          SplitPart(categoryId: 'c1', amount: Money.eur(-60)),
          SplitPart(categoryId: 'c2', amount: Money.eur(-40)),
        ]),
      );
      expect(result, isA<Ok<void, Failure>>());
      verify(
        () => repository.split('t1', [
          (categoryId: 'c1', cents: -60),
          (categoryId: 'c2', cents: -40),
        ]),
      ).called(1);
    });
  });

  test('entities can be built at run time', () {
    // Non-constant arguments run the constructors (coverage).
    final id = ['r1'].first;
    final cents = [100].first;
    expect(
      CategorizationRule(
        id: id,
        spaceId: id,
        matchKind: RuleMatchKind.exact,
        pattern: id,
        categoryId: id,
      ).hits,
      0,
    );
    expect(Category(id: id, spaceId: id).position, 0);
    expect(SplitPart(amount: Money.eur(cents)).categoryId, isNull);
    expect(
      SplitDraft(Money.eur(cents), [
        SplitPart(amount: Money.eur(cents)),
      ]).isValid,
      isFalse,
    );
    expect(
      TransactionSplit(
        id: id,
        transactionId: id,
        categoryId: id,
        amount: Money.eur(cents),
      ).amount.cents,
      cents,
    );
  });
}
