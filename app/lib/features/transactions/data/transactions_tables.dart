import 'package:drift/drift.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

/// Cached copy of `public.v_transactions`.
@DataClassName('TransactionRow')
class TransactionsTable extends Table {
  @override
  String get tableName => 'transactions';

  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get spaceId => text()();
  DateTimeColumn get bookedAt => dateTime()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();
  TextColumn get rawLabel => text()();
  TextColumn get normalizedLabel => text()();
  TextColumn get counterparty => text().nullable()();
  BoolColumn get isPending => boolean()();
  BoolColumn get isTransfer => boolean()();
  IntColumn get splitCount => integer()();
  TextColumn get categoryId => text().nullable()();
  BoolColumn get manuallyCategorized => boolean()();

  /// The shared space it is a shared expense of, if any.
  TextColumn get sharedSpaceId => text().nullable()();

  /// Who paid it, when it is a shared expense.
  TextColumn get paidBy => text().nullable()();

  /// Server version (see `public.transaction_versions`); 0 forces a fetch.
  IntColumn get version => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached copy of `public.transaction_splits`.
@DataClassName('TransactionSplitRow')
class TransactionSplitsTable extends Table {
  @override
  String get tableName => 'transaction_splits';

  TextColumn get id => text()();
  TextColumn get transactionId => text()();
  TextColumn get categoryId => text()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached copy of `public.categories`.
@DataClassName('CategoryRow')
class CategoriesTable extends Table {
  @override
  String get tableName => 'categories';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get nameKey => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get icon => text().nullable()();
  TextColumn get color => text().nullable()();
  TextColumn get systemKind => textEnum<CategorySystemKind>().nullable()();
  IntColumn get position => integer()();
  BoolColumn get hidden => boolean()();
  TextColumn get createdBy => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached copy of `public.categorization_rules`.
@DataClassName('CategorizationRuleRow')
class CategorizationRulesTable extends Table {
  @override
  String get tableName => 'categorization_rules';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get matchKind => textEnum<RuleMatchKind>()();
  TextColumn get pattern => text()();
  TextColumn get categoryId => text()();
  IntColumn get hits => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
