import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/ignored_series.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';
import 'package:zeni/features/provisions/domain/usecases/provision_changes.dart';

class _MockProvisions extends Mock implements ProvisionsRepository;

class _MockBudgets extends Mock implements BudgetsRepository;

Provision _provision({PaidOccurrence? lastPaid}) => Provision(
  id: 'p1',
  name: 'Insurance',
  amount: const Money.eur(120000),
  dueDates: const [DueDate(12, 15)],
  share: const Money.eur(10000),
  reserved: const Money.eur(110000),
  lastPaid: lastPaid,
);

PaidOccurrence _paid(int cents) => PaidOccurrence(
  dueOn: DateTime(2026, 12, 15),
  transactionId: 't1',
  paid: Money.eur(cents),
  shortfall: const Money.eur(0),
);

void main() {
  group('DueDate', () {
    test('falls on the last day of a short month', () {
      expect(const DueDate(2, 30).inYear(2027), DateTime(2027, 2, 28));
      expect(const DueDate(2, 29).inYear(2028), DateTime(2028, 2, 29));
      expect(const DueDate(12, 15).inYear(2026), DateTime(2026, 12, 15));
    });

    test('comes from any date and sorts in calendar order', () {
      expect(DueDate.of(DateTime(2030, 3, 4)), const DueDate(3, 4));
      final dates = [
        const DueDate(9, 1),
        const DueDate(3, 20),
        const DueDate(3, 4),
      ]..sort();
      expect(dates, const [DueDate(3, 4), DueDate(3, 20), DueDate(9, 1)]);
    });

    test('compares by value', () {
      expect(const DueDate(1, 2).hashCode, const DueDate(1, 2).hashCode);
      expect(const DueDate(1, 2), isNot(const DueDate(2, 1)));
      expect(const DueDate(1, 2).toString(), 'DueDate(1-2)');
    });
  });

  group('Provision', () {
    test('shows how far the last payment was from the amount', () {
      expect(_provision().lastDifference, isNull);
      expect(_provision(lastPaid: _paid(120000)).lastDifference, isNull);
      expect(
        _provision(lastPaid: _paid(125000)).lastDifference,
        const Money.eur(5000),
      );
      expect(
        _provision(lastPaid: _paid(119000)).lastDifference,
        const Money.eur(-1000),
      );
    });

    test('keeps its upcoming occurrence and tolerance', () {
      final provision = Provision(
        id: 'p1',
        name: 'Tax',
        amount: const Money.eur(30000),
        dueDates: const [DueDate(10, 15)],
        share: const Money.eur(0),
        reserved: const Money.eur(0),
        upcoming: UpcomingOccurrence(
          dueOn: DateTime(2027, 10, 15),
          monthsLeft: 10,
          reserved: const Money.eur(0),
        ),
      );
      expect(provision.upcoming!.monthsLeft, 10);
      expect(provision.signature, isNull);
    });
  });

  test('a recurring series knows its direction', () {
    RecurringSeries series(int cents) => RecurringSeries(
      signature: 'STREAMINGCO',
      accountId: 'a1',
      amount: Money.eur(cents),
      lastBookedOn: DateTime(2026, 11, 5),
      nextDueOn: DateTime(2026, 12, 5),
      expected: true,
    );
    expect(series(-1599).isDebit, isTrue);
    expect(series(250000).isDebit, isFalse);

    // Dismissed, it keeps its name, its side and its currency.
    final dismissed = IgnoredSeries.of(series(-1599));
    expect(
      dismissed,
      const IgnoredSeries(
        signature: 'STREAMINGCO',
        isDebit: true,
        currency: Currency.eur,
      ),
    );
    expect(dismissed.hashCode, IgnoredSeries.of(series(-999)).hashCode);
    expect(dismissed, isNot(IgnoredSeries.of(series(250000))));
  });

  test('a balance header keeps its amounts', () {
    const header = BalanceHeader(
      balance: Money.eur(500000),
      reserved: Money.eur(110000),
      plannedOut: Money.eur(1599),
      plannedIn: Money.eur(0),
      available: Money.eur(388401),
      monthEnd: Money.eur(498401),
    );
    expect(header.available, const Money.eur(388401));
  });

  test('shows the header of the currency of the budgets', () {
    BalanceHeader header(Currency currency) {
      final zero = Money.zero(currency);
      return BalanceHeader(
        balance: zero,
        reserved: zero,
        plannedOut: zero,
        plannedIn: zero,
        available: zero,
        monthEnd: zero,
      );
    }

    final francs = header(Currency('CHF'));
    final euros = header(Currency.eur);
    final chf = Currency('CHF');
    expect(mainHeader([francs, euros], Currency.eur), euros);
    expect(mainHeader([francs, euros], chf), francs);
    // Nothing in the main currency: the first there is.
    expect(mainHeader([francs], Currency.eur), francs);
    expect(mainHeader(const [], Currency.eur), isNull);
  });

  group('ProvisionChanges', () {
    late _MockProvisions provisions;
    late _MockBudgets budgets;
    late ProvisionChanges changes;
    final month = BudgetMonth(2026, 12);

    setUpAll(() {
      registerFallbackValue(const Money.eur(0));
      registerFallbackValue(BudgetMonth(2026, 1));
    });

    setUp(() {
      provisions = _MockProvisions();
      budgets = _MockBudgets();
      changes = ProvisionChanges(provisions, budgets);
      when(() => provisions.refresh(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      when(() => budgets.refresh(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      when(
        () => provisions.saveProvision(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          categoryId: any(named: 'categoryId'),
          dueDates: any(named: 'dueDates'),
          sourceTransactionId: any(named: 'sourceTransactionId'),
          provisionId: any(named: 'provisionId'),
        ),
      ).thenAnswer((_) async => const Ok(null));
    });

    Future<Result<void, Failure>> save({
      String name = ' Insurance ',
      int cents = 120000,
      List<DueDate> dueDates = const [DueDate(12, 15), DueDate(6, 15)],
      String? source = 't1',
    }) => changes.save(
      spaceId: 's1',
      month: month,
      name: name,
      amount: Money.eur(cents),
      categoryId: 'c1',
      dueDates: dueDates,
      sourceTransactionId: source,
    );

    test('saves a provision, then refreshes it and the budgets', () async {
      expect((await save()).isOk, isTrue);
      verify(
        () => provisions.saveProvision(
          spaceId: 's1',
          name: 'Insurance',
          amount: const Money.eur(120000),
          categoryId: 'c1',
          dueDates: const [DueDate(6, 15), DueDate(12, 15)],
          sourceTransactionId: 't1',
        ),
      ).called(1);
      verify(() => provisions.refresh('s1', month)).called(1);
      verify(() => budgets.refresh('s1', month)).called(1);
    });

    test('refuses what the server would refuse', () async {
      final refused = [
        await save(name: '  '),
        await save(name: 'x' * 51),
        await save(cents: 0),
        await save(dueDates: const []),
        await save(dueDates: const [DueDate(3, 1), DueDate(3, 20)]),
      ];
      for (final result in refused) {
        expect(result.failureOrNull, isA<InvalidInputFailure>());
      }
      verifyNever(() => provisions.refresh(any(), any()));
    });

    test('stops at the first failure', () async {
      when(() => provisions.deleteProvision('p1'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect(
        (await changes.delete(
          spaceId: 's1',
          month: month,
          provisionId: 'p1',
        )).failureOrNull,
        isA<NetworkFailure>(),
      );
      verifyNever(() => provisions.refresh(any(), any()));

      when(() => provisions.link('t1', 'p1'))
          .thenAnswer((_) async => const Ok(null));
      when(() => provisions.refresh(any(), any()))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect(
        (await changes.link(
          spaceId: 's1',
          month: month,
          transactionId: 't1',
          provisionId: 'p1',
        )).failureOrNull,
        isA<NetworkFailure>(),
      );
      verifyNever(() => budgets.refresh(any(), any()));
    });

    test('links or unlinks a transaction', () async {
      when(() => provisions.unlink('t1'))
          .thenAnswer((_) async => const Ok(null));
      expect(
        (await changes.link(
          spaceId: 's1',
          month: month,
          transactionId: 't1',
          provisionId: null,
        )).isOk,
        isTrue,
      );
      verify(() => provisions.unlink('t1')).called(1);
    });
  });
}
