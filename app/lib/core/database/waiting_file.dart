import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:zeni/core/database/waiting_database.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';

part 'waiting_file.g.dart';

/// The file of the changes the user made without a connection. It belongs to
/// one user, and only the Keystore of the phone gives the key that reads it.
///
/// Unlike the cache, it holds what nothing else knows: it stays when the
/// tables of the cache change, and when the server closes the session. It
/// only exists while something waits.
class WaitingFile {
  /// Creates the access to the file, kept in [_directory].
  new({
    this._storage = const FlutterSecureStorage(),
    this._directory = getApplicationSupportDirectory,
  });

  final FlutterSecureStorage _storage;
  final Future<Directory> Function() _directory;

  static const _keyName = 'zeni.waiting';

  /// Opening, closing and deleting must not overlap.
  Future<void> _last = Future.syncValue(null);

  bool _lost = false;

  /// Opens the changes of [userId]. Those of someone else are gone first.
  DatabaseConnection open(String userId) =>
      DatabaseConnection.delayed(_inTurn(() => _open(userId)));

  /// Closes [database], and leaves no file when nothing waits in it.
  Future<void> close(WaitingDatabase database) => _inTurn(() async {
    final empty = await _isEmpty(database);
    await database.close();
    if (empty) await _delete();
  });

  /// Leaves nothing on the phone, neither the file nor its key.
  Future<void> delete() => _inTurn(_delete);

  /// Whether the file held changes that could not be read back, since the
  /// last time this was asked: the user has to know.
  Future<bool> takeLost() => _inTurn(() async {
    final lost = _lost;
    _lost = false;
    return lost;
  });

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final done = _last.then((_) => action());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<DatabaseConnection> _open(String userId) async {
    final path = await _path;
    final (:owner, :key) = await _entry();
    var mine = owner == userId ? key : null;
    if (File(path).existsSync() &&
        (mine == null || !await _isReadable(path, mine))) {
      // Nobody's key, or a key that no longer opens it: work is lost. The
      // file of someone else goes in silence.
      _lost = owner == null || owner == userId;
      await _delete();
      mine = null;
    }
    return NativeDatabase.createBackgroundConnection(
      File(path),
      setup: _unlock(mine ?? await _newKey(userId)),
    );
  }

  Future<String> get _path async =>
      p.join((await _directory()).path, 'waiting');

  /// Who the file belongs to, and its key.
  Future<({String? owner, String? key})> _entry() async {
    try {
      final entry = await _storage.read(key: _keyName);
      if (entry?.split(' ') case [final owner, final key]) {
        return (owner: owner, key: key);
      }
    } on Object {
      // The Keystore no longer gives what it was given.
    }
    return (owner: null, key: null);
  }

  Future<String> _newKey(String userId) async {
    final random = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    try {
      await _storage.write(key: _keyName, value: '$userId $key');
    } on Object {
      // The file only lasts until the app stops.
    }
    return key;
  }

  static Future<bool> _isEmpty(WaitingDatabase database) async {
    try {
      final count = database.waitingChangesTable.id.count();
      final query = database.selectOnly(database.waitingChangesTable)
        ..addColumns([count]);
      return await query.map((row) => row.read(count)).getSingle() == 0;
    } on Object {
      // Already closed, or never readable: what it holds is not known.
      return false;
    }
  }

  Future<void> _delete() async {
    final path = await _path;
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (file.existsSync()) await file.delete();
    }
    try {
      await _storage.delete(key: _keyName);
    } on Object {
      // Without its file, a key opens nothing.
    }
  }
}

/// Changes that leave the file alone: for what runs while the app is closed,
/// which keeps and sends nothing.
class WaitingInMemory extends WaitingFile {
  @override
  DatabaseConnection open(String userId) =>
      DatabaseConnection(NativeDatabase.memory());

  @override
  Future<void> close(WaitingDatabase database) => database.close();

  @override
  Future<void> delete() async {}

  @override
  Future<bool> takeLost() async => false;
}

/// Gives [key] to SQLite, which encrypts every page with it.
DatabaseSetup _unlock(String key) => (database) {
  // An ordinary SQLite would ignore the key: better nothing kept than
  // something readable.
  if (database.select('PRAGMA cipher').isEmpty) {
    throw StateError('This SQLite does not encrypt.');
  }
  database
    ..execute("PRAGMA key = 'raw:$key'")
    // No temporary file: it would be readable.
    ..execute('PRAGMA temp_store = MEMORY');
};

/// Whether [key] opens a sound file.
Future<bool> _isReadable(String path, String key) => Isolate.run(() {
  final database = sqlite3.open(path);
  try {
    _unlock(key)(database);
    return database.select('PRAGMA quick_check(1)').single.columnAt(0) == 'ok';
  } on SqliteException {
    return false;
  } finally {
    database.close();
  }
});

@Riverpod(keepAlive: true)
WaitingFile waitingFile(Ref ref) => WaitingFile();

/// What the signed-in user changed and the server does not have yet. It
/// stays on the phone when the server closes the session: the same user
/// finds it again.
@Riverpod(keepAlive: true)
WaitingDatabase waitingDatabase(Ref ref) {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final file = ref.watch(waitingFileProvider);
  final userId = ref.watch(authUserIdProvider);
  final database = WaitingDatabase(
    userId == null ? NativeDatabase.memory() : file.open(userId),
  );
  ref.onDispose(
    () => unawaited(userId == null ? database.close() : file.close(database)),
  );
  return database;
}
