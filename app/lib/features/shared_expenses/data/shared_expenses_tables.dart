import 'package:drift/drift.dart';

/// Cached `public.shared_expenses` rows.
@DataClassName('SharedExpenseRow')
class SharedExpensesTable extends Table {
  @override
  String get tableName => 'shared_expenses';

  TextColumn get transactionId => text()();
  TextColumn get spaceId => text()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();
  TextColumn get payerId => text()();
  BoolColumn get balanced => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {transactionId};
}

/// Cached `public.shared_expense_shares` rows.
@DataClassName('ExpenseShareRow')
class ExpenseSharesTable extends Table {
  @override
  String get tableName => 'shared_expense_shares';

  TextColumn get transactionId => text()();
  TextColumn get userId => text()();
  IntColumn get amountCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {transactionId, userId};
}

/// Cached `public.settlements` rows.
@DataClassName('SettlementRow')
class SettlementsTable extends Table {
  @override
  String get tableName => 'settlements';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get fromUser => text()();
  TextColumn get toUser => text()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();
  TextColumn get transactionId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached `public.space_balance` rows.
@DataClassName('MemberBalanceRow')
class MemberBalancesTable extends Table {
  @override
  String get tableName => 'member_balances';

  TextColumn get spaceId => text()();
  TextColumn get currency => text()();
  TextColumn get userId => text()();
  IntColumn get netCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, currency, userId};
}

/// Cached `public.space_settle_plan` rows.
@DataClassName('SettleTransferRow')
class SettleTransfersTable extends Table {
  @override
  String get tableName => 'settle_transfers';

  TextColumn get spaceId => text()();
  TextColumn get currency => text()();
  TextColumn get fromUser => text()();
  TextColumn get toUser => text()();
  IntColumn get amountCents => integer()();

  /// The day of a transfer of the user that may have paid it
  /// (`public.settle_plan_payments`).
  DateTimeColumn get paidOn => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, currency, fromUser, toUser};
}
