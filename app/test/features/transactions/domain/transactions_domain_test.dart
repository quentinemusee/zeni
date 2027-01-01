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
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_day.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_query.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/domain/usecases/find_categories.dart';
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

    test('can move some of them before they are saved', () {
      final tree = CategoryTree(
        const [top1, top2, first],
        positions: const {'b': 0, 'z': 2},
      );
      expect([for (final c in tree.flattened) c.id], ['b', 'a', 'z']);
    });
  });

  test('categories are found by any part of their name', () {
    const names = ['Assurance habitation', 'Santé', 'Courses', 'Sorties'];
    final categories = [
      for (final name in names) Category(id: name, spaceId: 's1'),
    ];
    List<String> find(String text) => [
      for (final category in findCategories(
        categories,
        text,
        name: (category) => category.id,
      ))
        category.id,
    ];
    // Those that start with the text first, then in their order.
    expect(find('S'), ['Santé', 'Sorties', 'Assurance habitation', 'Courses']);
    expect(find('sante'), ['Santé']);
    expect(find('jardin'), isEmpty);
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
    bool matches(
      TransactionFilter filter,
      AccountTransaction transaction, {
      String searchable = '',
    }) => filter.matches(
      transaction,
      query: TransactionQuery.parse(filter.text, today: DateTime(2026, 12, 16)),
      isToSort: (transaction) => transaction.categoryId == 'u',
      searchable: (_) => searchable,
    );

    test('shows the current month of every account by default', () {
      const filter = TransactionFilter();
      expect(filter.span, PeriodSpan.month);
      expect(filter.offset, 0);
      expect(filter.isSearching, isFalse);
      expect(matches(filter, transaction('t1')), isTrue);
    });

    test('chooses accounts', () {
      final tx = transaction('t1');
      expect(matches(const TransactionFilter(accountIds: {'a2'}), tx), isFalse);
      expect(
        matches(const TransactionFilter(accountIds: {'a2', 'a1'}), tx),
        isTrue,
      );
    });

    test('chooses what is to sort, spent or earned', () {
      final spent = transaction('t1', categoryId: 'u');
      final earned = transaction('t2', cents: 5000);
      final moved = AccountTransaction(
        id: 't3',
        accountId: 'a1',
        spaceId: 's1',
        bookedAt: DateTime(2026, 12),
        amount: const Money.eur(-1000),
        rawLabel: '',
        normalizedLabel: '',
        isTransfer: true,
      );
      List<String> chosen(TransactionChoice choice) => [
        for (final transaction in [spent, earned, moved])
          if (matches(TransactionFilter(choice: choice), transaction))
            transaction.id,
      ];
      expect(chosen(TransactionChoice.all), ['t1', 't2', 't3']);
      expect(chosen(TransactionChoice.toSort), ['t1']);
      expect(chosen(TransactionChoice.spending), ['t1']);
      expect(chosen(TransactionChoice.income), ['t2']);
    });

    test('searches the texts it is given', () {
      const filter = TransactionFilter(text: ' Électri > 5 ');
      expect(filter.isSearching, isTrue);
      final tx = transaction('t1');
      expect(matches(filter, tx, searchable: 'electricite'), isTrue);
      expect(matches(filter, tx, searchable: 'gaz'), isFalse);
      expect(
        matches(filter, transaction('t2', cents: -400), searchable: 'electri'),
        isFalse,
      );
      expect(const TransactionFilter(text: '  ').isSearching, isFalse);
    });

    test('looks in every date for a text, not for what is to sort', () {
      expect(const TransactionFilter().looksEverywhere, isFalse);
      expect(const TransactionFilter(text: 'cafe').looksEverywhere, isTrue);
      expect(
        const TransactionFilter(choice: TransactionChoice.toSort)
            .looksEverywhere,
        isFalse,
      );
      expect(
        const TransactionFilter(choice: TransactionChoice.income)
            .looksEverywhere,
        isFalse,
      );
    });

    test('changes one choice at a time', () {
      const filter = TransactionFilter(
        text: 'cafe',
        accountIds: {'a1'},
        choice: TransactionChoice.spending,
        offset: -2,
      );
      final everyDate = filter.copyWith(span: null, offset: 0);
      expect(everyDate.span, isNull);
      expect(everyDate.offset, 0);
      expect(everyDate.text, 'cafe');
      expect(everyDate.accountIds, {'a1'});
      expect(everyDate.choice, TransactionChoice.spending);
      final other = filter.copyWith(
        span: filter.span,
        text: '',
        accountIds: {},
        choice: TransactionChoice.all,
      );
      expect(other.span, PeriodSpan.month);
      expect(other.offset, -2);
      expect(other.text, isEmpty);
      expect(other.accountIds, isEmpty);
      expect(other.choice, TransactionChoice.all);
    });
  });

  test('compares texts without case nor accents', () {
    expect(foldText('Été ÇA où ÿ'), 'ete ca ou y');
    expect(foldText('CB 12,50 €'), 'cb 12,50 €');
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
