import 'package:drift/drift.dart';

/// When the cache was last fetched: a line for everything, and one for each
/// part that says something alone. They go away with the data they date.
@DataClassName('LastSyncRow')
class LastSyncTable extends Table {
  @override
  String get tableName => 'last_sync';

  /// The place of what was fetched in `Synced`.
  IntColumn get id => integer().withDefault(const Constant(0))();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
