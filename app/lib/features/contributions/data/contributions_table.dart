import 'package:drift/drift.dart';

/// Cached contributions to the joint accounts of the user's shared spaces.
@DataClassName('ContributionsRow')
class ContributionsTable extends Table {
  @override
  String get tableName => 'contributions';

  TextColumn get spaceId => text()();

  /// JSON: what the server told, always read as a whole.
  TextColumn get content => text()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId};
}
