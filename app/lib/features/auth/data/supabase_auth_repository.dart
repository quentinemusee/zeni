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
  new(this._auth, this._functions, this._google);

  /// How long the server may take to delete an account: it tells the banks.
  static const deletionTimeout = Duration(minutes: 1);

  final GoTrueClient _auth;
  final FunctionsClient _functions;
  final GoogleIdTokenSource _google;

  /// The answer to a deletion never came: it may be done.
  bool _mayBeDeleted = false;

  @override
  String? get currentUserId => _auth.currentUser?.id;

  @override
  String? get currentEmail => _auth.currentUser?.email;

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

  @override
  Future<Result<void, Failure>> deleteAccount() async {
    try {
      await _functions
          .invoke('delete-account', body: {'confirm': true})
          .timeout(deletionTimeout);
    } on FunctionsHttpException catch (error) {
      if (error.status != 401) return Err(UnexpectedFailure(error));
      // The server no longer knows the user: a first try did work.
      if (!_mayBeDeleted) return const Err(UnauthorizedFailure());
    } on Object catch (error) {
      _mayBeDeleted = true;
      return Err(failureFromError(error));
    }
    return await signOut();
  }
}
