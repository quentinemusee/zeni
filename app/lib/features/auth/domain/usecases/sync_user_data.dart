import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// Refreshes the local cache with the signed-in user's profile and spaces.
final class SyncUserData {
  /// Creates the use case.
  const new(this._auth, this._profile, this._spaces);

  final AuthRepository _auth;
  final ProfileRepository _profile;
  final SpacesRepository _spaces;

  /// Runs the sync; returns the first failure, if any.
  Future<Result<void, Failure>> call() async {
    final userId = _auth.currentUserId;
    if (userId == null) return const Err(UnauthorizedFailure());

    final results = await Future.wait([
      _profile.refresh(userId),
      _spaces.refresh(),
    ]);
    for (final result in results) {
      if (result case Err(:final failure)) return Err(failure);
    }
    return const Ok(null);
  }
}
