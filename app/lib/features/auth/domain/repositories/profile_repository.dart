import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';

/// The signed-in user's profile, read from the local cache.
abstract interface class ProfileRepository {
  /// Emits the cached profile of [userId], or `null` until it is synced.
  Stream<UserProfile?> watchProfile(String userId);

  /// Fetches the profile of [userId] from the server into the cache.
  Future<Result<void, Failure>> refresh(String userId);

  /// Saves the [name] of [userId].
  Future<Result<void, Failure>> updateName(String userId, String name);

  /// Saves the interface [language] of [userId].
  Future<Result<void, Failure>> updateLanguage(
    String userId,
    AppLanguage language,
  );

  /// Saves the monthly [income] of [userId], `null` when they do not say it,
  /// and whether the members of their spaces see it.
  Future<Result<void, Failure>> updateIncome(
    String userId,
    Money? income, {
    required bool isShown,
  });
}
