import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/usecases/sync_user_data.dart';

/// Signs in with Google, then fills the local cache.
///
/// The profile and the personal space are created by the database at the
/// first sign-in; this only downloads them.
final class SignInWithGoogle {
  /// Creates the use case.
  const new(this._auth, this._sync);

  final AuthRepository _auth;
  final SyncUserData _sync;

  /// Runs the sign-in.
  Future<Result<void, Failure>> call() async {
    final signIn = await _auth.signInWithGoogle();
    if (signIn is Err) return signIn;
    // A failed first sync is not fatal: the home screen retries it.
    await _sync();
    return const Ok(null);
  }
}
