import 'dart:convert';
import 'dart:math';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';

/// [AuthRepository] on Supabase Auth: Google ID tokens exchanged for a
/// session, or an address and a password.
class SupabaseAuthRepository implements AuthRepository {
  /// Creates the repository. The links of the mails lead to the page that
  /// confirms an address or to the one of a new password; both hand them to
  /// the app.
  new(
    this._auth,
    this._functions,
    this._google, {
    required this._confirmPage,
    required this._resetPage,
  });

  /// How long the server may take to delete an account: it tells the banks.
  static const deletionTimeout = Duration(minutes: 1);

  final GoTrueClient _auth;
  final FunctionsClient _functions;
  final GoogleIdTokenSource _google;
  final Uri _confirmPage;
  final Uri _resetPage;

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
  bool get hasPassword {
    final about = _auth.currentUser?.appMetadata;
    final providers = about?['providers'];
    return about?['provider'] == 'email' ||
        providers is List && providers.contains('email');
  }

  @override
  Future<Result<void, Failure>> signInWithPassword({
    required String email,
    required String password,
  }) => _done(() => _auth.signInWithPassword(email: email, password: password));

  @override
  Future<Result<void, Failure>> signUp({
    required String email,
    required String name,
  }) => _done(
    () => _auth.signUp(
      email: email,
      password: _unknownPassword(),
      // Where `handle_new_user` reads the name of a Google account too.
      data: {'full_name': name},
      emailRedirectTo: '$_confirmPage',
    ),
  );

  /// What the server wants from a new account, and that nobody will know: it
  /// forgets it once the address is confirmed.
  static String _unknownPassword() {
    final random = Random.secure();
    return base64Url.encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  }

  @override
  Future<Result<void, Failure>> sendPasswordReset(String email) => _done(
    () => _auth.resetPasswordForEmail(email, redirectTo: '$_resetPage'),
  );

  @override
  Future<Result<void, Failure>> openLink(String code) async {
    final opened = await _done(() => _auth.exchangeCodeForSession(code));
    return switch (opened) {
      Ok() ||
      // The link was not tried: it is still good.
      Err(
        failure: NetworkFailure() ||
            TooManyAttemptsFailure() ||
            UnexpectedFailure(),
      ) => opened,
      // A code that this phone did not ask for, or that it has used already.
      Err() => const Err(LinkExpiredFailure()),
    };
  }

  @override
  Future<Result<void, Failure>> openCode({
    required String email,
    required String code,
    required AuthLink link,
  }) async {
    final opened = await _done(
      () => _auth.verifyOTP(
        email: email,
        token: code,
        type: switch (link) {
          AuthLink.confirm => OtpType.signup,
          AuthLink.reset => OtpType.recovery,
        },
      ),
    );
    return switch (opened) {
      Ok() ||
      // The code was not tried: it is still good.
      Err(
        failure: NetworkFailure() ||
            TooManyAttemptsFailure() ||
            UnexpectedFailure(),
      ) => opened,
      Err() => const Err(WrongCodeFailure()),
    };
  }

  @override
  Future<Result<void, Failure>> setPassword(String password) =>
      _done(() => _auth.updateUser(UserAttributes(password: password)));

  @override
  Future<Result<void, Failure>> changePassword({
    required String current,
    required String next,
  }) async {
    final email = currentEmail;
    if (email == null) return const Err(UnauthorizedFailure());
    // The server only asks for the current password where it is set to: a
    // sign-in with it proves the same everywhere.
    final proved = await signInWithPassword(email: email, password: current);
    if (!proved.isOk) return proved;
    return await _done(
      () => _auth.updateUser(
        UserAttributes(password: next, currentPassword: current),
      ),
    );
  }

  /// Runs [call], whose answer tells nothing more than its success.
  static Future<Result<void, Failure>> _done(
    Future<Object?> Function() call,
  ) async => (await guardRemote(call)).map((_) {});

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
