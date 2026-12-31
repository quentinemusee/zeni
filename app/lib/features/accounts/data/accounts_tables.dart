import 'package:drift/drift.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';

/// Cached copy of the `public.accounts` rows visible to the user.
@DataClassName('AccountRow')
class AccountsTable extends Table {
  @override
  String get tableName => 'accounts';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get connectionId => text().nullable()();
  TextColumn get kind => textEnum<AccountKind>()();
  TextColumn get name => text()();
  TextColumn get institutionName => text().nullable()();
  TextColumn get ibanMasked => text().nullable()();
  TextColumn get currency => text()();
  IntColumn get balanceCents => integer()();
  DateTimeColumn get balanceAt => dateTime().nullable()();
  IntColumn get expectedBalanceCents => integer().nullable()();
  BoolColumn get isCard => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached copy of the user's `public.bank_connections` rows.
@DataClassName('BankConnectionRow')
class BankConnectionsTable extends Table {
  @override
  String get tableName => 'bank_connections';

  TextColumn get id => text()();
  TextColumn get institutionName => text()();
  TextColumn get institutionCountry => text()();
  DateTimeColumn get consentExpiresAt => dateTime()();
  TextColumn get status => textEnum<BankConnectionStatus>()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached copy of `public.v_converted_net_worth`.
@DataClassName('ConvertedNetWorthRow')
class ConvertedNetWorthTable extends Table {
  @override
  String get tableName => 'converted_net_worth';

  TextColumn get spaceId => text()();
  TextColumn get currency => text()();
  IntColumn get totalCents => integer()();
  DateTimeColumn get ratesOn => dateTime()();

  /// The codes of the currencies without a rate, separated by commas.
  TextColumn get leftOut => text()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId};
}

/// Cached copy of `public.v_net_worth`.
@DataClassName('NetWorthRow')
class NetWorthTable extends Table {
  @override
  String get tableName => 'net_worth';

  TextColumn get spaceId => text()();
  TextColumn get kind => textEnum<AccountKind>()();
  TextColumn get currency => text()();
  IntColumn get balanceCents => integer()();
  IntColumn get accountCount => integer()();
  IntColumn get expectedBalanceCents => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, kind, currency};
}
