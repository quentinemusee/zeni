import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/auth/data/profiles_table.dart';
import 'package:zeni/features/spaces/data/spaces_table.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

part 'app_database.g.dart';

/// The local cache: the only source the interface reads from.
///
/// Encrypted with SQLCipher in milestone 8.
@DriftDatabase(tables: [ProfilesTable, SpacesTable])
class AppDatabase extends _$AppDatabase {
  /// Opens the on-device database, or [executor] in tests.
  new([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'zeni'));

  @override
  int get schemaVersion => 1;

  /// Deletes every cached row, for example at sign-out.
  Future<void> clearAll() => transaction(() async {
    for (final table in allTables) {
      await delete(table).go();
    }
  });
}

/// The app-wide database instance.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
}
