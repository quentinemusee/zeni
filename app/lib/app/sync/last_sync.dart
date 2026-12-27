import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';

part 'last_sync.g.dart';

/// Remembers, with the data itself, when it was last fetched.
class LastSyncStore {
  /// Creates the store in the cache.
  const new(this._database);

  final AppDatabase _database;

  /// When the last sync that worked started, `null` before the first one.
  Stream<DateTime?> watch() => _database
      .select(_database.lastSyncTable)
      .watchSingleOrNull()
      .map((row) => row?.at);

  /// A sync that started [at] a time worked.
  Future<void> write(DateTime at) => _database
      .into(_database.lastSyncTable)
      .insertOnConflictUpdate(
        LastSyncTableCompanion.insert(id: const Value(0), at: at),
      );
}

@Riverpod(keepAlive: true)
LastSyncStore lastSyncStore(Ref ref) =>
    LastSyncStore(ref.watch(appDatabaseProvider));

/// When what the screens show was fetched, `null` when nothing ever was.
@riverpod
Stream<DateTime?> lastSync(Ref ref) => ref.watch(lastSyncStoreProvider).watch();
