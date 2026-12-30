import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/data/contributions_dtos.dart';
import 'package:zeni/features/contributions/data/contributions_remote_data_source.dart';
import 'package:zeni/features/contributions/data/drift_contributions_repository.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';

class _MockRemote extends Mock implements ContributionsRemoteDataSource;

void main() {
  late AppDatabase database;
  late _MockRemote remote;
  late DriftContributionsRepository repository;
  final december = BudgetMonth(2026, 12);

  final content = ContributionsDto.fromJson(const {
    'plans': [
      {
        'valid_from': '2027-01-01',
        'mode': null,
        'need_cents': null,
        'computed_cents': null,
        'currency': null,
        'due_day': null,
        'shares': null,
      },
      {
        'valid_from': '2026-09-01',
        'mode': 'custom',
        'need_cents': 100000,
        'computed_cents': 98000,
        'currency': 'EUR',
        'due_day': 5,
        'shares': {'u1': 60000, 'u2': 40000},
      },
    ],
    'need': [
      {
        'kind': 'budget',
        'item_id': 'b1',
        'currency': 'EUR',
        'amount_cents': 90000,
      },
      {
        'kind': 'something_new',
        'item_id': 'x1',
        'currency': 'EUR',
        'amount_cents': 8000,
      },
    ],
    'members': [
      {
        'month': '2026-12-01',
        'user_id': 'u1',
        'currency': 'EUR',
        'expected_cents': 60000,
        'received_cents': 60000,
        'extra_cents': 5000,
        'due_on': '2026-12-05',
        'arrived_on': '2026-12-03',
        'is_late': false,
      },
      {
        'month': '2026-12-01',
        'user_id': null,
        'currency': 'EUR',
        'expected_cents': null,
        'received_cents': 1000,
        'extra_cents': 0,
        'due_on': null,
        'arrived_on': null,
        'is_late': false,
      },
    ],
    'transfers': [
      {
        'transaction_id': 't1',
        'status': 'known',
        'user_id': 'u1',
        'month': '2026-12-01',
        'exceptional': true,
      },
      {
        'transaction_id': 't2',
        'status': 'unknown',
        'user_id': null,
        'month': null,
        'exceptional': false,
      },
      {
        'transaction_id': 't3',
        'status': 'rejected',
        'user_id': null,
        'month': null,
        'exceptional': false,
      },
      {
        'transaction_id': 't4',
        'status': 'something_new',
        'user_id': null,
        'month': null,
        'exceptional': false,
      },
      {
        'transaction_id': 't5',
        'status': 'uncounted',
        'user_id': 'u1',
        'month': '2026-12-01',
        'exceptional': false,
      },
    ],
  });

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = _MockRemote();
    repository = DriftContributionsRepository(database, remote);
    when(() => remote.call(any(), any())).thenAnswer((_) async {});
  });
  tearDown(() => database.close());

  test('keeps what the server tells, and skips what it adds later', () async {
    when(() => remote.fetch('h', DateTime(2026, 12)))
        .thenAnswer((_) async => content);

    expect(await repository.watch('h').first, isNull);
    expect((await repository.refresh('h', december)).isOk, isTrue);
    final contributions = (await repository.watch('h').first)!;

    expect(contributions.latestPlan, isNull);
    final plan = contributions.planOf(december)!;
    expect(plan.mode, ContributionMode.custom);
    expect(plan.need, const Money.eur(100000));
    expect(plan.dueDay, 5);
    expect(plan.shares, const {'u1': Money.eur(60000), 'u2': Money.eur(40000)});
    expect(contributions.need, const [
      (kind: NeedKind.budget, itemId: 'b1', amount: Money.eur(90000)),
    ]);

    final [mine, former] = contributions.of(december);
    expect(mine.userId, 'u1');
    expect(mine.expected, const Money.eur(60000));
    expect(mine.extra, const Money.eur(5000));
    expect(mine.dueOn, DateTime(2026, 12, 5));
    expect(mine.arrivedOn, DateTime(2026, 12, 3));
    expect(mine.isLate, isFalse);
    expect(former.userId, isNull);
    expect(former.expected, isNull);
    expect(former.received, const Money.eur(1000));

    expect(contributions.transfers.keys, ['t1', 't2', 't3', 't5']);
    expect(contributions.transfers['t1'], (
      transactionId: 't1',
      origin: TransferOrigin.member,
      userId: 'u1',
      month: december,
      isExtra: true,
    ));
    expect(contributions.unknownTransfers, ['t2']);
    expect(contributions.transfers['t3']?.origin, TransferOrigin.elsewhere);
    expect(contributions.transfersOf(mine), ['t1']);
    expect(contributions.transfersOf(mine, counted: false), ['t5']);
    expect(contributions.transfersOf(former, counted: false), isEmpty);
    expect(await repository.watch('other').first, isNull);
  });

  test('knows nothing as long as the server does not', () async {
    when(() => remote.fetch('h', any())).thenAnswer((_) async => null);

    expect((await repository.refresh('h', december)).isOk, isTrue);
    expect(await repository.watch('h').first, isNull);
  });

  test('proposes a plan, with the parts only when they were chosen', () async {
    Future<void> propose(ContributionMode mode) async {
      final result = await repository.propose(
        'h',
        mode: mode,
        need: const Money.eur(100000),
        dueDay: 5,
        shares: const {'u1': Money.eur(70000), 'u2': Money.eur(30000)},
      );
      expect(result.isOk, isTrue);
    }

    await propose(ContributionMode.incomeRatio);
    verify(
      () => remote.call('propose_contributions', {
        'p_space_id': 'h',
        'p_mode': 'income_ratio',
        'p_need_cents': 100000,
        'p_due_day': 5,
      }),
    ).called(1);

    await propose(ContributionMode.custom);
    verify(
      () => remote.call('propose_contributions', {
        'p_space_id': 'h',
        'p_mode': 'custom',
        'p_need_cents': 100000,
        'p_due_day': 5,
        'p_shares': {'u1': 70000, 'u2': 30000},
      }),
    ).called(1);
  });

  test('stops, and tells who sent a transfer', () async {
    expect((await repository.stop('h')).isOk, isTrue);
    verify(() => remote.call('stop_contributions', {'p_space_id': 'h'}))
        .called(1);

    expect((await repository.setSender('t2', null)).isOk, isTrue);
    verify(
      () => remote.call('set_contribution', {
        'p_transaction_id': 't2',
        'p_user_id': null,
      }),
    ).called(1);
  });

  test('says when the server refuses', () async {
    when(() => remote.call(any(), any()))
        .thenThrow(const PostgrestException(message: 'no', code: '42501'));
    expect(
      (await repository.setSender('t2', 'u1')).failureOrNull,
      isA<UnauthorizedFailure>(),
    );
  });
}
