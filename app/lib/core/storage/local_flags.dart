import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'local_flags.g.dart';

/// Yes or no answers remembered on the phone across launches.
class LocalFlags {
  /// Creates the store.
  const new([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  /// Whether [key] was set; false when nothing can be read.
  Future<bool> read(String key) async {
    try {
      return await _storage.read(key: key) == 'true';
    } on Object {
      return false;
    }
  }

  /// Remembers [value] for [key]; only this launch knows it when it fails.
  Future<void> write(String key, {required bool value}) async {
    try {
      await _storage.write(key: key, value: '$value');
    } on Object {
      return;
    }
  }
}

@Riverpod(keepAlive: true)
LocalFlags localFlags(Ref ref) => const LocalFlags();
