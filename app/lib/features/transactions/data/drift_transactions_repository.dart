import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/streams.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';
import 'package:zeni/features/transactions/data/transactions_dtos.dart';
import 'package:zeni/features/transactions/data/transactions_remote_data_source.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/entities/whole_names.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

/// [TransactionsRepository] backed by the drift cache and Supabase.
class DriftTransactionsRepository implements TransactionsRepository {
  /// Creates the repository.
  new(this._database, this._remote, {this._waiting});

  final AppDatabase _database;
  final TransactionsRemoteDataSource _remote;

  /// The changes kept on the phone, to show above what the cache holds;
  /// `null` to read what the server said.
  final Stream<List<WaitingChange>> Function()? _waiting;

  /// [saved] with what [layOver] makes of the changes that wait.
  Stream<T> _asLeft<T>(
    Stream<T> saved,
    T Function(T saved, List<WaitingChange> changes) layOver,
  ) => switch (_waiting) {
    null => saved,
    final waiting => combineLatest(saved, waiting(), layOver),
  };

  /// SQLite limits the number of variables in one statement.
  static const _idsPerStatement = 500;

  Future<Map<String, int>> _localVersions() async {
    final table = _database.transactionsTable;
    final query = _database.selectOnly(table)
      ..addColumns([table.id, table.version]);
    final rows = await query.get();
    return {
      for (final row in rows) row.read(table.id)!: row.read(table.version)!,
    };
  }

  @override
  Stream<List<AccountTransaction>> watchTransactions() => _asLeft(
    (_database.select(_database.transactionsTable)..orderBy([
          (table) => OrderingTerm.desc(table.bookedAt),
          (table) => OrderingTerm.asc(table.id),
        ]))
        .watch()
        .map((rows) {
          final whole = wholeLabels(rows.map((row) => row.rawLabel));
          return [
            for (final row in rows)
              row.toEntity(wholeLabel: whole[row.rawLabel]),
          ];
        }),
    layOverTransactions,
  );

  @override
  Stream<List<Category>> watchCategories() => _database
      .select(_database.categoriesTable)
      .watch()
      .map((rows) => [for (final row in rows) row.toEntity()]);

  @override
  Stream<List<TransactionSplit>> watchSplits(String transactionId) => _asLeft(
    (_database.select(_database.transactionSplitsTable)
          ..where((table) => table.transactionId.equals(transactionId))
          ..orderBy([(table) => OrderingTerm.asc(table.amountCents)]))
        .watch()
        .map((rows) => [for (final row in rows) _split(row)]),
    (saved, changes) => layOverSplits(transactionId, saved, changes),
  );

  @override
  Stream<Map<String, List<TransactionSplit>>> watchParts() {
    final splits = _database.transactionSplitsTable;
    final transactions = _database.transactionsTable;
    final query =
        _database.select(splits).join([
            innerJoin(
              transactions,
              transactions.id.equalsExp(splits.transactionId),
              useColumns: false,
            ),
          ])
          ..where(
            transactions.splitCount.isBiggerThanValue(1) |
                transactions.sharedSpaceId.isNotNull(),
          )
          ..orderBy([OrderingTerm.asc(splits.amountCents)]);
    return _asLeft(
      query.watch().map((rows) {
        final parts = <String, List<TransactionSplit>>{};
        for (final row in rows) {
          final split = _split(row.readTable(splits));
          (parts[split.transactionId] ??= []).add(split);
        }
        return parts;
      }),
      layOverParts,
    );
  }

  static TransactionSplit _split(TransactionSplitRow row) => TransactionSplit(
    id: row.id,
    transactionId: row.transactionId,
    categoryId: row.categoryId,
    amount: Money(row.amountCents, Currency.fromCode(row.currency)),
  );

  @override
  Stream<List<CategorizationRule>> watchRules() =>
      (_database.select(
        _database.categorizationRulesTable,
      )..orderBy([(table) => OrderingTerm.asc(table.pattern)])).watch().map(
        (rows) => [
          for (final row in rows)
            CategorizationRule(
              id: row.id,
              spaceId: row.spaceId,
              matchKind: row.matchKind,
              pattern: row.pattern,
              categoryId: row.categoryId,
              hits: row.hits,
            ),
        ],
      );

  @override
  Future<Result<void, Failure>> refresh() => guardRemote(() async {
    final (versions, categories, rules, local) = await (
      _remote.fetchTransactionVersions(),
      _remote.fetchCategories(),
      _remote.fetchRules(),
      _localVersions(),
    ).wait;
    // Only the transactions whose version changed are fetched; the ones the
    // server no longer lists are gone.
    final stale = [
      for (final MapEntry(:key, :value) in versions.entries)
        if (local[key] != value) key,
    ];
    final gone = [
      for (final id in local.keys)
        if (!versions.containsKey(id)) id,
    ];
    // Past a page of changes, paging through everything is fewer requests.
    final everything = stale.length > TransactionsRemoteDataSource.pageSize;
    final (transactions, splits) = everything
        ? await (_remote.fetchAllTransactions(), _remote.fetchAllSplits()).wait
        : await (
            _remote.fetchTransactions(stale),
            _remote.fetchSplits(stale),
          ).wait;
    final currencies = {for (final dto in transactions) dto.id: dto.currency};
    final replaced = [...gone, ...stale];
    await _database.transaction(() async {
      if (everything) {
        await _database.delete(_database.transactionsTable).go();
        await _database.delete(_database.transactionSplitsTable).go();
      } else {
        for (var from = 0; from < replaced.length; from += _idsPerStatement) {
          final chunk = replaced.sublist(
            from,
            min(from + _idsPerStatement, replaced.length),
          );
          await (_database.delete(
            _database.transactionsTable,
          )..where((table) => table.id.isIn(chunk))).go();
          await (_database.delete(
            _database.transactionSplitsTable,
          )..where((table) => table.transactionId.isIn(chunk))).go();
        }
      }
      // Categories and rules are small: replace the whole sets.
      await _database.delete(_database.categoriesTable).go();
      await _database.delete(_database.categorizationRulesTable).go();
      await _database.batch((batch) {
        batch
          ..insertAll(_database.transactionsTable, [
            for (final dto in transactions)
              TransactionsTableCompanion.insert(
                id: dto.id,
                accountId: dto.accountId,
                spaceId: dto.spaceId,
                bookedAt: dto.bookedAt,
                amountCents: dto.amountCents,
                currency: dto.currency,
                rawLabel: dto.rawLabel,
                normalizedLabel: dto.normalizedLabel,
                counterparty: Value(dto.counterparty),
                isPending: dto.status == 'pending',
                isTransfer: dto.transferPairId != null,
                splitCount: dto.splitCount,
                categoryId: Value(dto.categoryId),
                manuallyCategorized: dto.manuallyCategorized,
                sharedSpaceId: Value(dto.sharedSpaceId),
                paidBy: Value(dto.paidBy),
                version: Value(dto.version),
              ),
          ], mode: InsertMode.insertOrReplace)
          ..insertAll(_database.transactionSplitsTable, [
            for (final dto in splits)
              if (currencies[dto.transactionId] case final currency?)
                TransactionSplitsTableCompanion.insert(
                  id: dto.id,
                  transactionId: dto.transactionId,
                  categoryId: dto.categoryId,
                  amountCents: dto.amountCents,
                  currency: currency,
                ),
          ], mode: InsertMode.insertOrReplace)
          ..insertAll(_database.categoriesTable, categories.map(_categoryRow))
          ..insertAll(_database.categorizationRulesTable, [
            for (final dto in rules)
              CategorizationRulesTableCompanion.insert(
                id: dto.id,
                spaceId: dto.spaceId,
                matchKind: dto.matchKind,
                pattern: dto.pattern,
                categoryId: dto.categoryId,
                hits: dto.hits,
              ),
          ]);
      });
    });
  });

  @override
  Future<Result<void, Failure>> refreshCategories() => guardRemote(() async {
    final categories = await _remote.fetchCategories();
    await _database.transaction(() async {
      await _database.delete(_database.categoriesTable).go();
      await _database.batch(
        (batch) => batch.insertAll(
          _database.categoriesTable,
          categories.map(_categoryRow),
        ),
      );
    });
  });

  static CategoriesTableCompanion _categoryRow(CategoryDto dto) =>
      CategoriesTableCompanion.insert(
        id: dto.id,
        spaceId: dto.spaceId,
        parentId: Value(dto.parentId),
        nameKey: Value(dto.nameKey),
        name: Value(dto.name),
        icon: Value(dto.icon),
        color: Value(dto.color),
        systemKind: Value(dto.systemKind),
        position: dto.position,
        hidden: dto.hidden,
        createdBy: Value(dto.createdBy),
      );

  /// Runs [write] on the server, then refreshes the cache.
  ///
  /// With [apply], the cache is not waited for: once the server has taken the
  /// change, [apply] writes what it is known to make of it, and the refresh
  /// that brings the rest runs behind. The next sync brings it anyway.
  Future<Result<T, Failure>> _write<T>(
    Future<T> Function() write, {
    Future<void> Function(T value)? apply,
  }) async {
    final result = await guardRemote(write);
    if (result case Ok(:final value)) {
      if (apply != null) {
        await apply(value);
        unawaited(refresh());
        return result;
      }
      final refreshed = await refresh();
      if (refreshed case Err(:final failure)) return Err(failure);
    }
    return result;
  }

  Future<CategoryRow?> _category(String id) => (_database.select(
    _database.categoriesTable,
  )..where((table) => table.id.equals(id))).getSingleOrNull();

  Future<void> _patch(String id, CategoriesTableCompanion values) =>
      (_database.update(
        _database.categoriesTable,
      )..where((table) => table.id.equals(id))).write(values);

  /// The place after the last category of [spaceId] under [parentId].
  Future<int> _lastPosition(String spaceId, String? parentId) async {
    final table = _database.categoriesTable;
    final siblings =
        await (_database.select(table)..where(
              (table) =>
                  table.spaceId.equals(spaceId) &
                  (parentId == null
                      ? table.parentId.isNull()
                      : table.parentId.equals(parentId)),
            ))
            .get();
    return siblings.fold<int>(0, (last, row) => max(last, row.position)) + 1;
  }

  @override
  Future<Result<int, Failure>> setCategory(
    String transactionId,
    String categoryId, {
    required bool learn,
    required bool applyToPast,
  }) => _write(
    () => _remote.setCategory(
      transactionId,
      categoryId,
      learn: learn,
      applyToPast: applyToPast,
    ),
  );

  @override
  Future<Result<void, Failure>> split(
    String transactionId,
    List<({String categoryId, int cents})> parts,
  ) => _write(() => _remote.split(transactionId, parts));

  @override
  Future<Result<String, Failure>> createCategory({
    required String spaceId,
    required String name,
    String? parentId,
    String? icon,
    String? color,
  }) => _write(
    () => _remote.createCategory(
      spaceId: spaceId,
      name: name,
      parentId: parentId,
      icon: icon,
      color: color,
    ),
    apply: (id) async {
      final position = await _lastPosition(spaceId, parentId);
      await _database
          .into(_database.categoriesTable)
          .insertOnConflictUpdate(
            CategoriesTableCompanion.insert(
              id: id,
              spaceId: spaceId,
              parentId: Value(parentId),
              name: Value(name.trim()),
              icon: Value(icon),
              color: Value(color),
              position: position,
              hidden: false,
            ),
          );
    },
  );

  @override
  Future<Result<void, Failure>> copyCategory(CategoryCopy copy) =>
      _write(() async {
        Future<String> create(CategoryLook look, {String? parentId}) =>
            _remote.createCategory(
              spaceId: copy.spaceId,
              name: look.name,
              parentId: parentId,
              icon: look.icon,
              color: look.color,
            );
        final mainId = copy.mainId ?? await create(copy.main);
        // One at a time: the server puts each after the last one.
        for (final look in copy.subcategories) {
          await create(look, parentId: mainId);
        }
        for (final id in copy.hiddenIds) {
          await _remote.setCategoryHidden(id, hidden: false);
        }
      });

  @override
  Future<Result<void, Failure>> updateCategory(
    String categoryId, {
    required String? name,
    required String? icon,
    required String? color,
  }) => _write(
    () => _remote.updateCategory(
      categoryId,
      name: name,
      icon: icon,
      color: color,
    ),
    apply: (_) => _database.transaction(() async {
      final before = await _category(categoryId);
      if (before == null) return;
      await _patch(
        categoryId,
        CategoriesTableCompanion(
          // Without a name, a default one shows its translated name again.
          name: Value(switch (name?.trim()) {
            null || '' => null,
            final name => name,
          }),
          icon: Value(icon),
          color: Value(color),
        ),
      );
      // The subcategories that had the colour of their group follow it.
      final old = before.color;
      if (old == null || old == color) return;
      await (_database.update(_database.categoriesTable)..where(
            (table) =>
                table.parentId.equals(categoryId) & table.color.equals(old),
          ))
          .write(CategoriesTableCompanion(color: Value(color)));
    }),
  );

  @override
  Future<Result<void, Failure>> moveCategory(
    String categoryId, {
    required String? parentId,
  }) => _write(
    () => _remote.moveCategory(categoryId, parentId: parentId),
    apply: (_) async {
      final moved = await _category(categoryId);
      if (moved == null) return;
      await _patch(
        categoryId,
        CategoriesTableCompanion(
          parentId: Value(parentId),
          position: Value(await _lastPosition(moved.spaceId, parentId)),
        ),
      );
    },
  );

  @override
  Future<Result<void, Failure>> setCategoryHidden(
    String categoryId, {
    required bool hidden,
  }) => _write(
    () => _remote.setCategoryHidden(categoryId, hidden: hidden),
    apply: (_) =>
        _patch(categoryId, CategoriesTableCompanion(hidden: Value(hidden))),
  );

  @override
  Future<Result<void, Failure>> reorderCategories(
    String spaceId,
    String? parentId,
    List<String> categoryIds,
  ) => _write(
    () => _remote.reorderCategories(spaceId, parentId, categoryIds),
    apply: (_) => _database.transaction(() async {
      for (final (index, id) in categoryIds.indexed) {
        await _patch(id, CategoriesTableCompanion(position: Value(index)));
      }
    }),
  );

  @override
  Future<Result<void, Failure>> deleteCategory(String categoryId) => _write(
    () => _remote.deleteCategory(categoryId),
    // What it held goes where the server puts it: the refresh tells.
    apply: (_) => (_database.delete(
      _database.categoriesTable,
    )..where((table) => table.id.equals(categoryId))).go(),
  );

  @override
  Future<Result<void, Failure>> createRule(
    String spaceId,
    String fragment,
    String categoryId,
  ) => _write(() => _remote.createRule(spaceId, fragment, categoryId));

  @override
  Future<Result<void, Failure>> deleteRule(String ruleId) =>
      _write(() => _remote.deleteRule(ruleId));
}

extension on TransactionRow {
  AccountTransaction toEntity({String? wholeLabel}) => AccountTransaction(
    id: id,
    accountId: accountId,
    spaceId: spaceId,
    bookedAt: bookedAt,
    amount: Money(amountCents, Currency.fromCode(currency)),
    rawLabel: rawLabel,
    wholeLabel: wholeLabel,
    normalizedLabel: normalizedLabel,
    counterparty: counterparty,
    isPending: isPending,
    isTransfer: isTransfer,
    splitCount: splitCount,
    categoryId: categoryId,
    manuallyCategorized: manuallyCategorized,
    sharedSpaceId: sharedSpaceId,
    paidBy: paidBy,
  );
}

extension on CategoryRow {
  Category toEntity() => Category(
    id: id,
    spaceId: spaceId,
    parentId: parentId,
    nameKey: nameKey,
    name: name,
    icon: icon,
    color: color,
    systemKind: systemKind,
    position: position,
    hidden: hidden,
    createdBy: createdBy,
  );
}
