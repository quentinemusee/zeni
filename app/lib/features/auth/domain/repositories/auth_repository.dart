import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';

/// Authentication of the current user.
abstract interface class AuthRepository {
  /// The id of the signed-in user, or `null`.
  String? get currentUserId;

  /// The address of the Google account they signed in with, or `null`.
  String? get currentEmail;

  /// Shows the Google account picker and opens a session.
  ///
  /// Fails with [CancelledFailure] if the user closes the picker.
  Future<Result<void, Failure>> signInWithGoogle();

  /// Emits whether the last session ended without the user asking for it,
  /// now and each time it changes.
  Stream<bool> watchSessionLost();

  /// Closes the session: the local cache goes with it.
  Future<Result<void, Failure>> signOut();

  /// Deletes the account and everything about the user, for good, then
  /// closes the session. When it fails, it can be asked again.
  Future<Result<void, Failure>> deleteAccount();
}
