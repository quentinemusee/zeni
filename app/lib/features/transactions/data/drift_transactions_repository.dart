import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/transactions/data/transactions_remote_data_source.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

/// [TransactionsRepository] backed by the drift cache and Supabase.
class DriftTransactionsRepository implements TransactionsRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final TransactionsRemoteDataSource _remote;

  @override
  Stream<List<AccountTransaction>> watchTransactions() =>
      (_database.select(_database.transactionsTable)..orderBy([
            (table) => OrderingTerm.desc(table.bookedAt),
            (table) => OrderingTerm.asc(table.id),
          ]))
          .watch()
          .map((rows) => [for (final row in rows) row.toEntity()]);

  @override
  Stream<List<Category>> watchCategories() => _database
      .select(_database.categoriesTable)
      .watch()
      .map((rows) => [for (final row in rows) row.toEntity()]);

  @override
  Stream<List<TransactionSplit>> watchSplits(String transactionId) =>
      (_database.select(_database.transactionSplitsTable)
            ..where((table) => table.transactionId.equals(transactionId))
            ..orderBy([(table) => OrderingTerm.asc(table.amountCents)]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                TransactionSplit(
                  id: row.id,
                  transactionId: row.transactionId,
                  categoryId: row.categoryId,
                  amount: Money(
                    row.amountCents,
                    Currency.fromCode(row.currency),
                  ),
                ),
            ],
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
    final (transactions, splits, categories, rules) = await (
      _remote.fetchTransactions(),
      _remote.fetchSplits(),
      _remote.fetchCategories(),
      _remote.fetchRules(),
    ).wait;
    final currencies = {for (final dto in transactions) dto.id: dto.currency};
    // Replace whole sets: removed rows must disappear.
    await _database.transaction(() async {
      await _database.delete(_database.transactionsTable).go();
      await _database.delete(_database.transactionSplitsTable).go();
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
              ),
          ])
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
          ])
          ..insertAll(_database.categoriesTable, [
            for (final dto in categories)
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
              ),
          ])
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

  /// Runs [write] on the server, then refreshes the cache.
  Future<Result<T, Failure>> _write<T>(Future<T> Function() write) async {
    final result = await guardRemote(write);
    if (result case Ok()) {
      final refreshed = await refresh();
      if (refreshed case Err(:final failure)) return Err(failure);
    }
    return result;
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
  Future<Result<void, Failure>> createCategory({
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
  );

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
  );

  @override
  Future<Result<void, Failure>> setCategoryHidden(
    String categoryId, {
    required bool hidden,
  }) => _write(() => _remote.setCategoryHidden(categoryId, hidden: hidden));

  @override
  Future<Result<void, Failure>> reorderCategories(
    String spaceId,
    String? parentId,
    List<String> categoryIds,
  ) => _write(() => _remote.reorderCategories(spaceId, parentId, categoryIds));

  @override
  Future<Result<void, Failure>> deleteCategory(String categoryId) =>
      _write(() => _remote.deleteCategory(categoryId));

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
  AccountTransaction toEntity() => AccountTransaction(
    id: id,
    accountId: accountId,
    spaceId: spaceId,
    bookedAt: bookedAt,
    amount: Money(amountCents, Currency.fromCode(currency)),
    rawLabel: rawLabel,
    normalizedLabel: normalizedLabel,
    counterparty: counterparty,
    isPending: isPending,
    isTransfer: isTransfer,
    splitCount: splitCount,
    categoryId: categoryId,
    manuallyCategorized: manuallyCategorized,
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
  );
}
