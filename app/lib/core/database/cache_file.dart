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

part 'cache_file.g.dart';

/// The file of the local cache. It belongs to one user, and only the Keystore
/// of the phone gives the key that reads it.
///
/// It is only a cache: when anything does not fit (another user, other tables,
/// a lost key, a damaged file), it is thrown away and the next sync fills a new
/// one.
class CacheFile {
  /// Creates the access to the file, kept in [_directory].
  new({
    this._storage = const FlutterSecureStorage(),
    this._directory = getApplicationSupportDirectory,
    this._oldDirectory = getApplicationDocumentsDirectory,
  });

  final FlutterSecureStorage _storage;
  final Future<Directory> Function() _directory;
  final Future<Directory> Function() _oldDirectory;

  static const _keyName = 'zeni.cache';

  /// Opening, closing and deleting must not overlap.
  Future<void> _last = Future.syncValue(null);

  /// Opens the cache of [userId], whose tables are those of [version].
  DatabaseConnection open(String userId, {required int version}) =>
      DatabaseConnection.delayed(_inTurn(() => _open(userId, version)));

  /// Closes [database]: what still writes to it fails.
  Future<void> close(GeneratedDatabase database) => _inTurn(database.close);

  /// Leaves nothing on the phone, neither the file nor its key.
  Future<void> delete() => _inTurn(_delete);

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final done = _last.then((_) => action());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<DatabaseConnection> _open(String userId, int version) async {
    final path = await _path;
    var key = await _keyOf(userId);
    if (key == null || !await _isReadable(path, key, version)) {
      await _delete();
      key = await _newKey(userId);
    }
    return NativeDatabase.createBackgroundConnection(
      File(path),
      setup: _unlock(key),
    );
  }

  Future<String> get _path async => p.join((await _directory()).path, 'cache');

  /// The key of the file when it belongs to [userId].
  Future<String?> _keyOf(String userId) async {
    try {
      final entry = await _storage.read(key: _keyName);
      return switch (entry?.split(' ')) {
        [final owner, final key] when owner == userId => key,
        _ => null,
      };
    } on Object {
      // The Keystore no longer gives what it was given.
      return null;
    }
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

  Future<void> _delete() async {
    final path = await _path;
    // The versions before the encryption kept a readable file.
    final old = p.join((await _oldDirectory()).path, 'zeni.sqlite');
    for (final name in [path, old]) {
      for (final suffix in ['', '-journal', '-wal', '-shm']) {
        final file = File('$name$suffix');
        if (file.existsSync()) await file.delete();
      }
    }
    try {
      await _storage.delete(key: _keyName);
    } on Object {
      // Without its file, a key opens nothing.
    }
  }
}

/// A cache that leaves the file alone: for what runs while the app is closed,
/// and could open or delete the file while the app starts.
class CacheInMemory extends CacheFile {
  @override
  DatabaseConnection open(String userId, {required int version}) =>
      DatabaseConnection(NativeDatabase.memory());

  @override
  Future<void> close(GeneratedDatabase database) => database.close();

  @override
  Future<void> delete() async {}
}

/// Gives [key] to SQLite, which encrypts every page with it.
DatabaseSetup _unlock(String key) => (database) {
  // An ordinary SQLite would ignore the key: better no cache than a readable
  // one.
  if (database.select('PRAGMA cipher').isEmpty) {
    throw StateError('This SQLite does not encrypt.');
  }
  database
    ..execute("PRAGMA key = 'raw:$key'")
    // No temporary file: it would be readable.
    ..execute('PRAGMA temp_store = MEMORY');
};

/// Whether [key] opens a sound file with the tables of [version], or there is
/// no file yet.
Future<bool> _isReadable(String path, String key, int version) =>
    Isolate.run(() {
      if (!File(path).existsSync()) return true;
      final database = sqlite3.open(path);
      try {
        _unlock(key)(database);
        final check = database.select('PRAGMA quick_check(1)').single;
        return check.columnAt(0) == 'ok' && database.userVersion == version;
      } on SqliteException {
        return false;
      } finally {
        database.close();
      }
    });

@Riverpod(keepAlive: true)
CacheFile cacheFile(Ref ref) => CacheFile();
