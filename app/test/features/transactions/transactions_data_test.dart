import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/transactions/data/drift_transactions_repository.dart';
import 'package:zeni/features/transactions/data/transactions_dtos.dart';
import 'package:zeni/features/transactions/data/transactions_remote_data_source.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';

class MockTransactionsRemote extends Mock
    implements TransactionsRemoteDataSource;

/// The server's side: transactions and their parts.
class _Server {
  final transactions = <String, TransactionDto>{};
  final splits = <TransactionSplitDto>[];

  /// Adds or replaces a transaction made of [parts] (category → cents).
  void put(
    String id,
    Map<String, int> parts, {
    int version = 1,
    String? sharedWith,
  }) {
    transactions[id] = TransactionDto(
      id: id,
      accountId: 'a1',
      spaceId: 's1',
      bookedAt: DateTime(2026, 12, 14),
      amountCents: parts.values.fold(0, (sum, cents) => sum + cents),
      currency: 'EUR',
      rawLabel: 'CB $id',
      normalizedLabel: id,
      status: 'booked',
      splitCount: parts.length,
      manuallyCategorized: false,
      version: version,
      categoryId: parts.length == 1 ? parts.keys.single : null,
      sharedSpaceId: sharedWith,
    );
    splits
      ..removeWhere((split) => split.transactionId == id)
      ..addAll([
        for (final MapEntry(key: category, value: cents) in parts.entries)
          TransactionSplitDto(
            id: '$id/$category',
            transactionId: id,
            categoryId: category,
            amountCents: cents,
          ),
      ]);
  }

  void remove(String id) {
    transactions.remove(id);
    splits.removeWhere((split) => split.transactionId == id);
  }
}

void main() {
  late AppDatabase database;
  late MockTransactionsRemote remote;
  late DriftTransactionsRepository repository;
  late _Server server;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = MockTransactionsRemote();
    repository = DriftTransactionsRepository(database, remote);
    server = _Server();
    when(remote.fetchTransactionVersions).thenAnswer(
      (_) async => {
        for (final dto in server.transactions.values) dto.id: dto.version,
      },
    );
    when(() => remote.fetchTransactions(any())).thenAnswer((call) async {
      final ids = call.positionalArguments.single as List<String>;
      return [for (final id in ids) ?server.transactions[id]];
    });
    when(() => remote.fetchSplits(any())).thenAnswer((call) async {
      final ids = call.positionalArguments.single as List<String>;
      return [
        for (final split in server.splits)
          if (ids.contains(split.transactionId)) split,
      ];
    });
    when(remote.fetchAllTransactions)
        .thenAnswer((_) async => server.transactions.values.toList());
    when(remote.fetchAllSplits).thenAnswer((_) async => [...server.splits]);
    when(remote.fetchCategories).thenAnswer((_) async => const []);
    when(remote.fetchRules).thenAnswer((_) async => const []);
  });
  tearDown(() => database.close());

  Future<Map<String, int>> cached() async => {
    for (final transaction in await repository.watchTransactions().first)
      transaction.id: transaction.amount.cents,
  };

  test('a sync only asks for what changed', () async {
    server
      ..put('t1', {'food': -1000})
      ..put('t2', {'food': -2000})
      ..put('t3', {'food': -3000});
    expect((await repository.refresh()).isOk, isTrue);
    expect(await cached(), {'t1': -1000, 't2': -2000, 't3': -3000});

    server
      ..put('t2', {'food': -1500, 'home': -1000}, version: 2)
      ..remove('t3')
      ..put('t4', {'food': -4000});
    clearInteractions(remote);
    expect((await repository.refresh()).isOk, isTrue);
    expect(await cached(), {'t1': -1000, 't2': -2500, 't4': -4000});
    verify(() => remote.fetchTransactions(['t2', 't4'])).called(1);
    verifyNever(remote.fetchAllTransactions);
    // The parts of a transaction that is gone go with it.
    expect(await repository.watchSplits('t3').first, isEmpty);
    expect(
      [
        for (final split in await repository.watchSplits('t2').first)
          (split.categoryId, split.amount.cents),
      ],
      [('food', -1500), ('home', -1000)],
    );
  });

  test('the categories may come alone', () async {
    when(remote.fetchCategories).thenAnswer(
      (_) async => const [
        CategoryDto(id: 'food', spaceId: 's1', position: 1, hidden: false),
      ],
    );
    expect((await repository.refreshCategories()).isOk, isTrue);
    expect(
      [
        for (final category in await repository.watchCategories().first)
          category.id,
      ],
      ['food'],
    );
    verifyNever(remote.fetchTransactionVersions);

    when(remote.fetchCategories).thenThrow(const SocketException('offline'));
    expect(
      (await repository.refreshCategories()).failureOrNull,
      isA<NetworkFailure>(),
    );
  });

  test('past a page of changes, everything is fetched at once', () async {
    for (var i = 0; i <= TransactionsRemoteDataSource.pageSize; i++) {
      server.put('t$i', {'food': -100 - i});
    }
    expect((await repository.refresh()).isOk, isTrue);
    expect(
      await cached(),
      hasLength(TransactionsRemoteDataSource.pageSize + 1),
    );
    verifyNever(() => remote.fetchTransactions(any()));
  });

  test('the parts are those of split or shared transactions', () async {
    server
      ..put('whole', {'food': -1000})
      ..put('split', {'food': -1500, 'home': -1000})
      ..put('shared', {'food': -4000}, sharedWith: 'h');
    await repository.refresh();
    final parts = await repository.watchParts().first;
    expect(
      {
        for (final MapEntry(:key, :value) in parts.entries)
          key: {for (final part in value) part.categoryId: part.amount},
      },
      {
        'split': {
          'food': const Money.eur(-1500),
          'home': const Money.eur(-1000),
        },
        'shared': {'food': const Money.eur(-4000)},
      },
    );
  });

  test('a change is read back, a refused one changes nothing', () async {
    server.put('t1', {'other': -1000});
    await repository.refresh();
    when(
      () => remote.setCategory(
        't1',
        'food',
        learn: any(named: 'learn'),
        applyToPast: any(named: 'applyToPast'),
      ),
    ).thenAnswer((_) async {
      server.put('t1', {'food': -1000}, version: 2);
      return 3;
    });
    final result = await repository.setCategory(
      't1',
      'food',
      learn: true,
      applyToPast: true,
    );
    expect(result.valueOrNull, 3);
    final transactions = await repository.watchTransactions().first;
    expect(transactions.single.categoryId, 'food');

    when(() => remote.split('t1', any())).thenThrow(Exception('refused'));
    clearInteractions(remote);
    final refused = await repository.split('t1', const []);
    expect(refused.failureOrNull, isA<UnexpectedFailure>());
    verifyNever(remote.fetchTransactionVersions);
  });

  test('who created a category is kept', () async {
    when(remote.fetchCategories).thenAnswer(
      (_) async => const [
        CategoryDto(id: 'c1', spaceId: 'h', position: 0, hidden: false),
        CategoryDto(
          id: 'c2',
          spaceId: 'h',
          position: 1,
          hidden: false,
          name: 'Garden',
          createdBy: 'u2',
        ),
      ],
    );
    await repository.refresh();
    final categories = await repository.watchCategories().first;
    expect(
      {for (final category in categories) category.id: category.createdBy},
      {'c1': null, 'c2': 'u2'},
    );
  });

  test('a category moves, and the categories are read again', () async {
    when(() => remote.moveCategory('c2', parentId: 'c1'))
        .thenAnswer((_) async {});
    final result = await repository.moveCategory('c2', parentId: 'c1');
    expect(result.isOk, isTrue);
    verify(() => remote.moveCategory('c2', parentId: 'c1')).called(1);
  });

  group('a copy', () {
    late List<String> done;

    setUp(() {
      done = [];
      when(
        () => remote.createCategory(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          parentId: any(named: 'parentId'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
        ),
      ).thenAnswer((call) async {
        final named = call.namedArguments;
        final path = [?named[#parentId], named[#name]].join('/');
        done.add('$path in ${named[#spaceId]}, ${named[#icon]}');
        return path;
      });
      when(() => remote.setCategoryHidden(any(), hidden: false)).thenAnswer(
        (call) async => done.add('show ${call.positionalArguments.single}'),
      );
    });

    const garden = (name: 'Garden', icon: 'park', color: null);
    const tools = (name: 'Tools', icon: 'build', color: null);
    const plants = (name: 'Plants', icon: 'spa', color: null);

    test('starts with the main category', () async {
      final result = await repository.copyCategory(
        const CategoryCopy(
          spaceId: 'me',
          main: garden,
          subcategories: [tools, plants],
        ),
      );
      expect(result.isOk, isTrue);
      expect(done, [
        'Garden in me, park',
        'Garden/Tools in me, build',
        'Garden/Plants in me, spa',
      ]);
      // What was created is read back.
      verify(remote.fetchCategories).called(1);
    });

    test('only does what is missing', () async {
      await repository.copyCategory(
        const CategoryCopy(
          spaceId: 'me',
          main: garden,
          mainId: 'g',
          subcategories: [tools],
          hiddenIds: ['g'],
        ),
      );
      expect(done, ['g/Tools in me, build', 'show g']);
    });
  });
}
