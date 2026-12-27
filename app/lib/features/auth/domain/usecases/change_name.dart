import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

/// Saves the name the signed-in user is known by, also in their spaces.
final class ChangeName {
  /// Creates the use case.
  const new(this._auth, this._profile);

  /// The longest name the screens have room for.
  static const maxLength = 50;

  final AuthRepository _auth;
  final ProfileRepository _profile;

  /// Saves [name], which cannot be empty.
  Future<Result<void, Failure>> call(String name) {
    final userId = _auth.currentUserId;
    final trimmed = name.trim();
    if (userId == null) {
      return Future.syncValue(const Err(UnauthorizedFailure()));
    }
    if (trimmed.isEmpty || trimmed.length > maxLength) {
      return Future.syncValue(const Err(InvalidInputFailure()));
    }
    return _profile.updateName(userId, trimmed);
  }
}
