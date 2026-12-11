import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';

/// Authentication of the current user.
abstract interface class AuthRepository {
  /// The id of the signed-in user, or `null`.
  String? get currentUserId;

  /// Emits the signed-in user id (or `null`) each time it changes.
  Stream<String?> watchUserId();

  /// Shows the Google account picker and opens a session.
  ///
  /// Fails with [CancelledFailure] if the user closes the picker.
  Future<Result<void, Failure>> signInWithGoogle();

  /// Closes the session and wipes the local cache.
  Future<Result<void, Failure>> signOut();
}
