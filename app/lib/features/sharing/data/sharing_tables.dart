import 'package:drift/drift.dart';

/// Cached members of the user's shared spaces.
@DataClassName('SpaceMemberRow')
class SpaceMembersTable extends Table {
  @override
  String get tableName => 'space_members';

  TextColumn get spaceId => text()();
  TextColumn get userId => text()();
  TextColumn get displayName => text()();
  TextColumn get avatarUrl => text().nullable()();
  BoolColumn get isOwner => boolean()();
  BoolColumn get trustAll => boolean()();
  DateTimeColumn get joinedAt => dateTime()();
  IntColumn get monthlyIncomeCents => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, userId};
}

/// Cached requests of the user's shared spaces.
@DataClassName('SpaceRequestRow')
class SpaceRequestsTable extends Table {
  @override
  String get tableName => 'space_requests';

  TextColumn get id => text()();
  TextColumn get spaceId => text()();
  TextColumn get kind => text()();

  /// JSON.
  TextColumn get payload => text()();

  /// JSON, if any.
  TextColumn get previous => text().nullable()();
  TextColumn get status => text()();
  TextColumn get createdBy => text().nullable()();
  TextColumn get decidedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// JSON object: accepted by user id.
  TextColumn get votes => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached other sources of the common accounts.
@DataClassName('AccountSourceRow')
class AccountSourcesTable extends Table {
  @override
  String get tableName => 'account_sources';

  TextColumn get accountId => text()();
  TextColumn get ownerId => text()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, ownerId};
}

/// Cached levels at which personal accounts show in shared spaces.
@DataClassName('AccountVisibilityRow')
class AccountVisibilitiesTable extends Table {
  @override
  String get tableName => 'account_visibilities';

  TextColumn get accountId => text()();
  TextColumn get spaceId => text()();
  TextColumn get level => text()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, spaceId};
}
