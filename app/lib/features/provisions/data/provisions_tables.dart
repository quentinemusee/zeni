import 'package:drift/drift.dart';

/// Cached `public.provision_progress` rows of the current budget month.
@DataClassName('ProvisionRow')
class ProvisionsTable extends Table {
  @override
  String get tableName => 'provisions';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get name => text()();
  TextColumn get currency => text()();
  IntColumn get amountCents => integer()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get signature => text().nullable()();

  /// The due dates as `MM-DD`, comma separated, in calendar order.
  TextColumn get dueDates => text()();
  IntColumn get shareCents => integer()();
  IntColumn get reservedCents => integer()();
  DateTimeColumn get nextDueOn => dateTime().nullable()();
  IntColumn get nextMonthsLeft => integer().nullable()();
  IntColumn get nextReservedCents => integer().nullable()();
  DateTimeColumn get lastDueOn => dateTime().nullable()();
  TextColumn get lastTransactionId => text().nullable()();
  IntColumn get lastPaidCents => integer().nullable()();
  IntColumn get lastShortfallCents => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached `public.recurring_series` rows.
@DataClassName('RecurringSeriesRow')
class RecurringSeriesTable extends Table {
  @override
  String get tableName => 'recurring_series';

  TextColumn get spaceId => text()();
  IntColumn get position => integer()();
  TextColumn get signature => text()();
  TextColumn get accountId => text()();
  TextColumn get currency => text()();
  IntColumn get amountCents => integer()();
  DateTimeColumn get lastBookedOn => dateTime()();
  DateTimeColumn get nextDueOn => dateTime()();
  BoolColumn get expected => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, position};
}

/// Cached `public.ignored_series` rows: what a member stopped expecting.
@DataClassName('IgnoredSeriesRow')
class IgnoredSeriesTable extends Table {
  @override
  String get tableName => 'ignored_series';

  TextColumn get spaceId => text()();
  TextColumn get signature => text()();
  BoolColumn get isDebit => boolean()();
  TextColumn get currency => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, signature, isDebit, currency};
}

/// Cached `public.balance_header` rows.
@DataClassName('BalanceHeaderRow')
class BalanceHeadersTable extends Table {
  @override
  String get tableName => 'balance_headers';

  TextColumn get spaceId => text()();
  TextColumn get currency => text()();
  IntColumn get balanceCents => integer()();
  IntColumn get reservedCents => integer()();
  IntColumn get plannedOutCents => integer()();
  IntColumn get plannedInCents => integer()();
  IntColumn get availableCents => integer()();
  IntColumn get monthEndCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, currency};
}

/// Cached links of transactions to provisions.
@DataClassName('ProvisionLinkRow')
class ProvisionLinksTable extends Table {
  @override
  String get tableName => 'provision_links';

  TextColumn get spaceId => text()();
  TextColumn get transactionId => text()();
  TextColumn get provisionId => text()();

  @override
  Set<Column<Object>> get primaryKey => {transactionId};
}
