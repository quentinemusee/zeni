import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

/// Saves the interface language of the signed-in user.
final class ChangeLanguage {
  /// Creates the use case.
  const new(this._auth, this._profile);

  final AuthRepository _auth;
  final ProfileRepository _profile;

  /// Saves [language].
  Future<Result<void, Failure>> call(AppLanguage language) {
    final userId = _auth.currentUserId;
    if (userId == null) {
      return Future.syncValue(const Err(UnauthorizedFailure()));
    }
    return _profile.updateLanguage(userId, language);
  }
}
