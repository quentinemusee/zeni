import 'package:drift/drift.dart';

part 'waiting_database.g.dart';

/// The changes the user made without a connection, in the order they were
/// made.
@DataClassName('WaitingChangeRow')
class WaitingChangesTable extends Table {
  @override
  String get tableName => 'waiting_changes';

  /// The order in which they are sent.
  IntColumn get seq => integer().autoIncrement()();

  /// The id the server takes once.
  TextColumn get id => text().unique()();
  TextColumn get userId => text()();
  TextColumn get kind => text()();

  /// What it changes: a transaction, an account, the inbox.
  TextColumn get target => text()();

  /// What the user asked for and what the screen showed, as JSON with its
  /// own version.
  TextColumn get payload => text()();
  DateTimeColumn get madeAt => dateTime()();

  /// `waiting`, `sending`, `sent` or `returned`.
  TextColumn get state => text()();

  /// Whether it may have reached the server.
  BoolColumn get left => boolean()();
  IntColumn get attempts => integer()();

  /// The answer of the server, once it gave one.
  TextColumn get word => text().nullable()();
}

/// What the user changed and the server does not have yet. Unlike the
/// cache, nothing else knows it: its file is never thrown away for a new
/// version, it has migrations.
///
/// When a table changes: add 1 to [schemaVersion], write the step in
/// [migration], run `dart run drift_dev schema dump
/// lib/core/database/waiting_database.dart drift_schemas/waiting/`, and add
/// to `waiting_file_test.dart` a file of the version before.
@DriftDatabase(tables: [WaitingChangesTable])
class WaitingDatabase extends _$WaitingDatabase {
  /// Opens the changes that [e] gives access to.
  new(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
      // A step for each version, from the oldest: `if (from < 2) ...`.
    },
    beforeOpen: (_) async {
      // The app stopped before an answer came: whether it reached the
      // server is not known, so it is sent again, under the same id.
      await (update(waitingChangesTable)
            ..where((row) => row.state.equals('sending')))
          .write(const WaitingChangesTableCompanion(state: Value('waiting')));
    },
  );
}
