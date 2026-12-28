import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';

part 'last_sync.g.dart';

/// What a sync brought, if not everything.
enum Synced {
  /// All that the screens show.
  everything,

  /// The accounts: when the cache has none, there is none.
  accounts,
}

/// Remembers, with the data itself, when it was last fetched.
class LastSyncStore {
  /// Creates the store in the cache.
  const new(this._database);

  final AppDatabase _database;

  /// When the last sync that brought [synced] started, `null` before the
  /// first one.
  Stream<DateTime?> watch([Synced synced = .everything]) =>
      (_database.select(_database.lastSyncTable)
            ..where((row) => row.id.equals(synced.index)))
          .watchSingleOrNull()
          .map((row) => row?.at);

  /// A sync that started [at] a time brought [synced].
  Future<void> write(DateTime at, [Synced synced = .everything]) async {
    try {
      await _database
          .into(_database.lastSyncTable)
          .insertOnConflictUpdate(
            LastSyncTableCompanion.insert(id: Value(synced.index), at: at),
          );
    } on SessionIsOver {
      // The user left meanwhile: nothing is left to date.
    }
  }
}

@Riverpod(keepAlive: true)
LastSyncStore lastSyncStore(Ref ref) =>
    LastSyncStore(ref.watch(appDatabaseProvider));

/// When what the screens show was fetched, `null` when nothing ever was.
@riverpod
Stream<DateTime?> lastSync(Ref ref) => ref.watch(lastSyncStoreProvider).watch();

/// Whether the server has already told the accounts of the user. Until then,
/// nothing says that there is none.
@riverpod
Stream<bool> accountsKnown(Ref ref) =>
    ref.watch(lastSyncStoreProvider).watch(.accounts).map((at) => at != null);
