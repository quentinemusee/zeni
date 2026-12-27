import 'package:drift/drift.dart';

/// When everything in the cache was last fetched: a single line, that goes
/// away with the data it dates.
@DataClassName('LastSyncRow')
class LastSyncTable extends Table {
  @override
  String get tableName => 'last_sync';

  /// The same for every sync.
  IntColumn get id => integer().withDefault(const Constant(0))();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
