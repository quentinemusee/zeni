import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';

/// Authentication of the current user.
abstract interface class AuthRepository {
  /// The id of the signed-in user, or `null`.
  String? get currentUserId;

  /// The address of the account they signed in with, or `null`.
  String? get currentEmail;

  /// Whether the signed-in user signs in with their address: they have a
  /// password, unless they left before choosing one.
  bool get hasPassword;

  /// Shows the Google account picker and opens a session.
  ///
  /// Fails with [CancelledFailure] if the user closes the picker.
  Future<Result<void, Failure>> signInWithGoogle();

  /// Opens a session with the [email] and the [password] of an account.
  ///
  /// Fails with [WrongCredentialsFailure] whether the address or the password
  /// is the wrong one, and with [EmailNotConfirmedFailure] until the link of
  /// the first mail was opened.
  Future<Result<void, Failure>> signInWithPassword({
    required String email,
    required String password,
  });

  /// Creates an account called [name] and has a link and a code sent to
  /// [email]: the account opens once one of them is, and its password is
  /// chosen then: one given before the address is proven could be someone
  /// else's. Nothing tells
  /// whether the address had an account already, unless the server does.
  Future<Result<void, Failure>> signUp({
    required String email,
    required String name,
  });

  /// Sends to [email] a link and a code to choose a new password, if it has
  /// an account; one that never confirmed its address does so by using them.
  Future<Result<void, Failure>> sendPasswordReset(String email);

  /// Opens the session that the [code] of a link of a mail stands for.
  ///
  /// Fails with [LinkExpiredFailure] when the link is no longer good; after
  /// any other failure, it may be tried again.
  Future<Result<void, Failure>> openLink(String code);

  /// Opens the session that the [code] of the last mail sent to [email]
  /// stands for; [link] tells which mail it was. Whoever reads the mail knows
  /// the code, on whichever device.
  ///
  /// Fails with [WrongCodeFailure] when the server does not take the code.
  Future<Result<void, Failure>> openCode({
    required String email,
    required String code,
    required AuthLink link,
  });

  /// Gives the signed-in user the [password] chosen after a link to do so.
  Future<Result<void, Failure>> setPassword(String password);

  /// Replaces the password of the signed-in user, who proves to be the one
  /// who knows the [current] one.
  Future<Result<void, Failure>> changePassword({
    required String current,
    required String next,
  });

  /// Emits whether the last session ended without the user asking for it,
  /// now and each time it changes.
  Stream<bool> watchSessionLost();

  /// Closes the session: the local cache goes with it.
  Future<Result<void, Failure>> signOut();

  /// Deletes the account and everything about the user, for good, then
  /// closes the session. When it fails, it can be asked again.
  Future<Result<void, Failure>> deleteAccount();
}
