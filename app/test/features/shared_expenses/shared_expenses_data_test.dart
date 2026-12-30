import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/shared_expenses/data/drift_shared_expenses_repository.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_dtos.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_remote_data_source.dart';
import 'package:zeni/features/spaces/data/drift_spaces_repository.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';
import 'package:zeni/features/spaces/data/spaces_remote_data_source.dart';

class _MockRemote extends Mock implements SharedExpensesRemoteDataSource;

class _MockSpacesRemote extends Mock implements SpacesRemoteDataSource;

void main() {
  late AppDatabase database;
  late _MockRemote remote;
  late DriftSharedExpensesRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = _MockRemote();
    repository = DriftSharedExpensesRepository(database, remote);
    when(() => remote.call<void>(any(), any())).thenAnswer((_) async {});
  });
  tearDown(() => database.close());

  test('caches the shared expenses, balances, plan and settlements', () async {
    when(remote.fetchExpenses).thenAnswer(
      (_) async => [
        SharedExpenseDto.fromJson(const {
          'transaction_id': 't1',
          'space_id': 'h',
          'amount_cents': -9000,
          'payer_id': 'u1',
          'balanced': true,
          'transactions': {'currency': 'EUR'},
          'shared_expense_shares': [
            {'user_id': 'u2', 'amount_cents': -4500},
            {'user_id': 'u1', 'amount_cents': -4500},
          ],
        }),
        SharedExpenseDto.fromJson(const {
          'transaction_id': 't2',
          'space_id': 'h',
          'amount_cents': -2000,
          'payer_id': 'u2',
          'balanced': false,
          'transactions': {'currency': 'EUR'},
        }),
      ],
    );
    when(remote.fetchSettlements).thenAnswer(
      (_) async => [
        SettlementDto.fromJson(const {
          'id': 'st1',
          'space_id': 'h',
          'from_user': 'u2',
          'to_user': 'u1',
          'amount_cents': 1000,
          'currency': 'EUR',
          'transaction_id': 'v1',
          'created_at': '2026-12-10T10:00:00Z',
        }),
      ],
    );
    when(() => remote.fetchBalances('h')).thenAnswer(
      (_) async => [
        MemberBalanceDto.fromJson(const {
          'currency': 'EUR',
          'user_id': 'u2',
          'net_cents': -3500,
        }),
        MemberBalanceDto.fromJson(const {
          'currency': 'EUR',
          'user_id': 'u1',
          'net_cents': 3500,
        }),
      ],
    );
    when(() => remote.fetchPlan('h')).thenAnswer(
      (_) async => [
        SettleTransferDto.fromJson(const {
          'currency': 'EUR',
          'from_user': 'u2',
          'to_user': 'u1',
          'amount_cents': 3500,
        }),
        SettleTransferDto.fromJson(const {
          'currency': 'USD',
          'from_user': 'u2',
          'to_user': 'u1',
          'amount_cents': 700,
        }),
      ],
    );
    when(() => remote.fetchPayments('h')).thenAnswer(
      (_) async => [
        DebtPaymentDto.fromJson(const {
          'currency': 'EUR',
          'from_user': 'u2',
          'to_user': 'u1',
          'booked_on': '2026-12-11',
        }),
      ],
    );

    expect((await repository.refresh('h')).isOk, isTrue);

    final expenses = await repository.watchExpenses().first;
    expect(expenses, hasLength(2));
    final groceries = expenses.firstWhere((e) => e.transactionId == 't1');
    expect(groceries.amount, const Money.eur(-9000));
    expect(groceries.payerId, 'u1');
    expect(groceries.balanced, isTrue);
    expect(groceries.shares, [
      (userId: 'u1', amount: const Money.eur(-4500)),
      (userId: 'u2', amount: const Money.eur(-4500)),
    ]);
    expect(expenses.firstWhere((e) => e.transactionId == 't2').shares, isEmpty);
    expect(await repository.watchBalances('h').first, [
      (spaceId: 'h', userId: 'u1', net: const Money.eur(3500)),
      (spaceId: 'h', userId: 'u2', net: const Money.eur(-3500)),
    ]);
    expect(await repository.watchPlan('h').first, [
      (
        spaceId: 'h',
        fromUser: 'u2',
        toUser: 'u1',
        amount: const Money.eur(3500),
      ),
      (
        spaceId: 'h',
        fromUser: 'u2',
        toUser: 'u1',
        amount: Money(700, Currency.fromCode('USD')),
      ),
    ]);
    // Of the two debts, the one a transfer may have paid.
    expect(await repository.watchPayments('h').first, [
      (
        fromUser: 'u2',
        toUser: 'u1',
        currency: Currency.eur,
        on: DateTime(2026, 12, 11),
      ),
    ]);
    final settlement = (await repository.watchSettlements('h').first).single;
    expect(settlement.amount, const Money.eur(1000));
    expect(settlement.transactionId, 'v1');
    expect(await repository.watchSettlements('other').first, isEmpty);
  });

  test('sends each change to its function', () async {
    const shares = [
      (userId: 'u1', amount: Money.eur(-3000)),
      (userId: 'u2', amount: Money.eur(-1000)),
    ];
    await repository.share(
      transactionId: 't1',
      spaceId: 'h',
      amount: const Money.eur(-4000),
      shares: shares,
    );
    verify(
      () => remote.call<void>('share_expense', {
        'p_transaction_id': 't1',
        'p_space_id': 'h',
        'p_amount_cents': -4000,
        'p_shares': [
          {'user_id': 'u1', 'amount_cents': -3000},
          {'user_id': 'u2', 'amount_cents': -1000},
        ],
      }),
    ).called(1);
    await repository.setShares('t1', null);
    verify(
      () => remote.call<void>('set_shared_expense_shares', {
        'p_transaction_id': 't1',
        'p_shares': null,
      }),
    ).called(1);
    await repository.setCategory('t1', 'c1');
    verify(
      () => remote.call<void>('set_shared_expense_category', {
        'p_transaction_id': 't1',
        'p_category_id': 'c1',
      }),
    ).called(1);
    await repository.unshare('t1');
    verify(
      () => remote.call<void>('unshare_expense', {'p_transaction_id': 't1'}),
    ).called(1);
    await repository.recordSettlement((
      spaceId: 'h',
      fromUser: 'u2',
      toUser: 'u1',
      amount: const Money.eur(3500),
    ));
    verify(
      () => remote.call<void>('record_settlement', {
        'p_space_id': 'h',
        'p_from': 'u2',
        'p_to': 'u1',
        'p_amount_cents': 3500,
        'p_currency': 'EUR',
      }),
    ).called(1);
    await repository.deleteSettlement('st1');
    verify(
      () => remote.call<void>('delete_settlement', {'p_settlement_id': 'st1'}),
    ).called(1);
  });

  test('a space keeps its default split in the cache', () async {
    final spacesRemote = _MockSpacesRemote();
    when(spacesRemote.fetchAll).thenAnswer(
      (_) async => [
        SpaceDto.fromJson(const {
          'id': 'h',
          'kind': 'shared',
          'name': 'Home',
          'budget_month_start_day': 1,
          'expense_split': {'u1': 70, 'u2': 30},
        }),
      ],
    );
    final spaces = DriftSpacesRepository(database, spacesRemote);
    await spaces.refresh();
    expect((await spaces.watchSpaces().first).single.expenseSplit, {
      'u1': 70,
      'u2': 30,
    });
  });
}
