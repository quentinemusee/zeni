import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Persists the Supabase session in the Android Keystore-backed secure
/// storage instead of the default shared preferences.
class SecureLocalStorage extends LocalStorage {
  /// Creates the storage; [storage] is injectable for tests.
  new([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _sessionKey = 'zeni.supabase.session';

  final FlutterSecureStorage _storage;

  /// Completes once the last session given is on the phone: Supabase does not
  /// wait for it.
  Future<void> get saved => _saved;
  Future<void> _saved = Future.value();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _sessionKey);

  @override
  Future<String?> accessToken() => _storage.read(key: _sessionKey);

  @override
  Future<void> persistSession(String persistSessionString) {
    final saving = _storage.write(
      key: _sessionKey,
      value: persistSessionString,
    );
    _saved = saving.then((_) {}, onError: (_) {});
    return saving;
  }

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _sessionKey);
}
