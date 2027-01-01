import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/provisions/data/drift_provisions_repository.dart';
import 'package:zeni/features/provisions/data/provisions_dtos.dart';
import 'package:zeni/features/provisions/data/provisions_remote_data_source.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/ignored_series.dart';

class _MockRemote extends Mock implements ProvisionsRemoteDataSource;

void main() {
  late AppDatabase database;
  late _MockRemote remote;
  late DriftProvisionsRepository repository;
  final month = BudgetMonth(2026, 12);

  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(<String>[]);
  });

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = _MockRemote();
    repository = DriftProvisionsRepository(database, remote);
  });
  tearDown(() => database.close());

  void serverReturns() {
    when(() => remote.fetchProvisions('s1', DateTime(2026, 12))).thenAnswer(
      (_) async => [
        ProvisionProgressDto.fromJson(const {
          'provision_id': 'p1',
          'name': 'Home insurance',
          'currency': 'EUR',
          'amount_cents': 120000,
          'category_id': 'c1',
          'signature': 'ASSURANCE',
          'due_dates': ['2000-06-15', '2000-12-15'],
          'share_cents': 20000,
          'reserved_cents': 100000,
          'next_due_on': '2026-12-15',
          'next_months_left': 1,
          'next_reserved_cents': 100000,
          'last_due_on': '2026-06-15',
          'last_transaction_id': 't1',
          'last_paid_cents': 125000,
          'last_shortfall_cents': 0,
        }),
        ProvisionProgressDto.fromJson(const {
          'provision_id': 'p2',
          'name': 'Tax',
          'currency': 'EUR',
          'amount_cents': 30000,
          'due_dates': ['2000-10-15'],
          'share_cents': 0,
          'reserved_cents': 0,
        }),
      ],
    );
    when(() => remote.fetchRecurring('s1')).thenAnswer(
      (_) async => [
        RecurringSeriesDto.fromJson(const {
          'signature': 'STREAMINGCO',
          'account_id': 'a1',
          'currency': 'EUR',
          'amount_cents': -1599,
          'last_booked_on': '2026-11-05',
          'next_due_on': '2026-12-05',
          'expected': true,
        }),
      ],
    );
    when(() => remote.fetchIgnored('s1')).thenAnswer(
      (_) async => [
        IgnoredSeriesDto.fromJson(const {
          'signature': 'MEALS',
          'direction': -1,
          'currency': 'EUR',
          'created_at': '2026-12-01T10:00:00Z',
        }),
      ],
    );
    when(() => remote.fetchHeader('s1')).thenAnswer(
      (_) async => [
        BalanceHeaderDto.fromJson(const {
          'currency': 'EUR',
          'balance_cents': 500000,
          'reserved_cents': 100000,
          'planned_out_cents': 1599,
          'planned_in_cents': 0,
          'available_cents': 398401,
          'month_end_cents': 498401,
        }),
      ],
    );
    when(() => remote.fetchMatches(['p1', 'p2'])).thenAnswer(
      (_) async => [
        ProvisionMatchDto.fromJson(const {
          'transaction_id': 't1',
          'provision_id': 'p1',
        }),
      ],
    );
  }

  test('due dates survive the cache', () {
    const dates = [DueDate(3, 4), DueDate(12, 31)];
    expect(DriftProvisionsRepository.encodeDueDates(dates), '03-04,12-31');
    expect(DriftProvisionsRepository.decodeDueDates('03-04,12-31'), dates);
    expect(DriftProvisionsRepository.decodeDueDates(''), isEmpty);
  });

  test('caches what the server computed', () async {
    serverReturns();
    expect((await repository.refresh('s1', month)).isOk, isTrue);

    final provisions = await repository.watchProvisions('s1').first;
    expect([for (final p in provisions) p.name], ['Home insurance', 'Tax']);
    final home = provisions.first;
    expect(home.dueDates, const [DueDate(6, 15), DueDate(12, 15)]);
    expect(home.upcoming!.reserved, const Money.eur(100000));
    expect(home.lastPaid!.paid, const Money.eur(125000));
    expect(home.lastDifference, const Money.eur(5000));
    expect(provisions.last.upcoming, isNull);
    expect(provisions.last.lastPaid, isNull);

    final series = await repository.watchRecurring('s1').first;
    expect(series.single.isDebit, isTrue);

    // What was dismissed waits in the cache, and leaves it once put back.
    const meals = IgnoredSeries(
      signature: 'MEALS',
      isDebit: true,
      currency: Currency.eur,
    );
    expect(await repository.watchIgnored('s1').first, [meals]);
    when(
      () => remote.setSeriesIgnored(
        spaceId: 's1',
        signature: any(named: 'signature'),
        amountCents: -1,
        currency: 'EUR',
        ignored: any(named: 'ignored'),
      ),
    ).thenAnswer((_) async {});
    expect((await repository.ignoreSeries('s1', series.single)).isOk, isTrue);
    expect(await repository.watchRecurring('s1').first, isEmpty);
    expect(await repository.watchIgnored('s1').first, [
      IgnoredSeries.of(series.single),
      meals,
    ]);
    expect((await repository.restoreSeries('s1', meals)).isOk, isTrue);
    expect(await repository.watchIgnored('s1').first, [
      IgnoredSeries.of(series.single),
    ]);
    final header = await repository.watchHeader('s1').first;
    expect(header.single.available, const Money.eur(398401));
    expect(await repository.watchLinks('s1').first, {'t1': 'p1'});
  });

  test('replaces the cache at each refresh', () async {
    serverReturns();
    await repository.refresh('s1', month);
    when(() => remote.fetchProvisions(any(), any()))
        .thenAnswer((_) async => []);
    when(() => remote.fetchMatches(any())).thenAnswer((_) async => []);
    await repository.refresh('s1', month);
    expect(await repository.watchProvisions('s1').first, isEmpty);
    expect(await repository.watchLinks('s1').first, isEmpty);
  });

  test('sends a provision with its due dates', () async {
    when(
      () => remote.createProvision(
        spaceId: any(named: 'spaceId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => remote.updateProvision(
        provisionId: any(named: 'provisionId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});

    Future<void> save(String? id) => repository.saveProvision(
      spaceId: 's1',
      name: 'Tax',
      amount: const Money.eur(30000),
      categoryId: null,
      dueDates: const [DueDate(2, 29)],
      sourceTransactionId: 't9',
      provisionId: id,
    );

    await save(null);
    await save('p2');
    final fields =
        verify(
              () => remote.createProvision(
                spaceId: 's1',
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, Object?>;
    expect(fields['p_due_dates'], ['2000-02-29']);
    expect(fields['p_source_transaction_id'], 't9');
    verify(
      () => remote.updateProvision(
        provisionId: 'p2',
        fields: any(named: 'fields'),
      ),
    ).called(1);
  });

  test('turns server errors into failures', () async {
    when(() => remote.deleteProvision('p1')).thenThrow(Exception('offline'));
    when(() => remote.link('t1', 'p1')).thenAnswer((_) async {});
    when(() => remote.unlink('t1')).thenAnswer((_) async {});

    expect(
      (await repository.deleteProvision('p1')).failureOrNull,
      isA<Failure>(),
    );
    expect((await repository.link('t1', 'p1')).isOk, isTrue);
    expect((await repository.unlink('t1')).isOk, isTrue);
  });
}
