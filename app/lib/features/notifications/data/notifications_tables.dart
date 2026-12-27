import 'package:drift/drift.dart';

/// Cached `public.notifications` rows.
@DataClassName('NotificationRow')
class NotificationsTable extends Table {
  @override
  String get tableName => 'notifications';

  TextColumn get id => text()();
  TextColumn get spaceId => text().nullable()();
  TextColumn get kind => text()();

  /// The JSON object of the server: its keys depend on [kind].
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get isRead => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// What the user wants to be told, from `public.notification_settings`,
/// `alert_thresholds` and `space_alert_mutes`: a single row.
@DataClassName('AlertSettingsRow')
class AlertSettingsTable extends Table {
  @override
  String get tableName => 'alert_settings';

  TextColumn get userId => text()();

  /// The names of the kinds turned on, as a JSON array.
  TextColumn get kinds => text()();

  /// The usual thresholds, as a JSON array.
  TextColumn get thresholds => text()();

  /// The thresholds of each budget that has its own, as a JSON object.
  TextColumn get ownThresholds => text()();

  /// The ids of the muted spaces, as a JSON array.
  TextColumn get mutedSpaces => text()();
  IntColumn get largeExpenseCents => integer().nullable()();
  BoolColumn get discreet => boolean()();

  /// The names of the kinds the server does not know, as a JSON array.
  TextColumn get unsupported => text()();

  @override
  Set<Column<Object>> get primaryKey => {userId};
}
