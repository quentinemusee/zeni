import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Remembers the space shown across launches.
class SelectedSpaceStore {
  /// Creates the store.
  const new([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  static const _key = 'selected_space_id';

  /// The space shown last, if any.
  Future<String?> read() => _storage.read(key: _key);

  /// Remembers [spaceId].
  Future<void> write(String spaceId) =>
      _storage.write(key: _key, value: spaceId);
}
