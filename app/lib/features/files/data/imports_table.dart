import 'package:drift/drift.dart';

/// Cached imports of the user's accounts: a single line, missing as long as
/// the server does not know about imports.
@DataClassName('ImportsRow')
class ImportsTable extends Table {
  @override
  String get tableName => 'imports';

  /// The same for every sync.
  IntColumn get id => integer().withDefault(const Constant(0))();

  /// JSON: what the server told, always read as a whole.
  TextColumn get content => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
