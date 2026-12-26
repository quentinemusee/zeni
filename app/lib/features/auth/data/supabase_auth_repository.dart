import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';

/// [AuthRepository] using Google ID tokens exchanged with Supabase Auth.
class SupabaseAuthRepository implements AuthRepository {
  /// Creates the repository.
  new(this._auth, this._google);

  final GoTrueClient _auth;
  final GoogleIdTokenSource _google;

  @override
  String? get currentUserId => _auth.currentUser?.id;

  @override
  Future<Result<void, Failure>> signInWithGoogle() async {
    final GoogleIdToken token;
    try {
      token = await _google.obtain();
    } on GoogleSignInException catch (error) {
      return Err(switch (error.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted => const CancelledFailure(),
        _ => UnexpectedFailure(error),
      });
    } on Object catch (error) {
      return Err(UnexpectedFailure(error));
    }
    return await guardRemote(
      () => _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: token.idToken,
        nonce: token.rawNonce,
      ),
    );
  }

  @override
  Stream<bool> watchSessionLost() => _auth.onAuthStateChange
      .handleError((_) {})
      .map((change) => change.signOutReason == SignOutReason.sessionExpired);

  @override
  Future<Result<void, Failure>> signOut() async {
    try {
      await _google.signOut();
    } on Object {
      // Forgetting the Google account is a convenience, not a requirement.
    }
    final result = await guardRemote(_auth.signOut);
    // The phone forgets the session first: without a network, only the server
    // still knows it, until it expires.
    return _auth.currentSession == null ? const Ok(null) : result;
  }
}
