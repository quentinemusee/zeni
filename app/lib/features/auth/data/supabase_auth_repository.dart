import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';

/// [AuthRepository] using Google ID tokens exchanged with Supabase Auth.
class SupabaseAuthRepository implements AuthRepository {
  /// Creates the repository.
  new(this._auth, this._google, this._database);

  final GoTrueClient _auth;
  final GoogleIdTokenSource _google;
  final AppDatabase _database;

  @override
  String? get currentUserId => _auth.currentUser?.id;

  @override
  Stream<String?> watchUserId() async* {
    yield currentUserId;
    yield* _auth.onAuthStateChange.map((state) => state.session?.user.id);
  }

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
  Future<Result<void, Failure>> signOut() async {
    // Local state goes first: even offline, signing out must wipe the cache.
    await _database.clearAll();
    try {
      await _google.signOut();
    } on Object {
      // Forgetting the Google account is a convenience, not a requirement.
    }
    return await guardRemote(_auth.signOut);
  }
}
