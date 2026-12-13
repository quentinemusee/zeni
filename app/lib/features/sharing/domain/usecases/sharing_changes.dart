import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// The longest name of a shared space.
const spaceNameMaxLength = 50;

/// Changes to shared spaces, followed by a refresh of what they change.
class SharingChanges {
  /// Creates the use case.
  const new(this._sharing, this._spaces);

  final SharingRepository _sharing;
  final SpacesRepository _spaces;

  /// The trimmed [name], or null when it is not a valid space name.
  static String? validName(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty || trimmed.length > spaceNameMaxLength
        ? null
        : trimmed;
  }

  /// Creates a shared space; returns its id.
  Future<Result<String, Failure>> create(String name) async {
    final valid = validName(name);
    if (valid == null) return const Err(InvalidInputFailure());
    final created = await _sharing.createSharedSpace(valid);
    if (created case Ok(:final value)) {
      final refreshed = await _spaces.refresh();
      if (refreshed case Err(:final failure)) return Err(failure);
      return Ok(value);
    }
    return created;
  }

  /// Renames a shared space.
  Future<Result<void, Failure>> rename(String spaceId, String name) async {
    final valid = validName(name);
    if (valid == null) return const Err(InvalidInputFailure());
    return await _thenRefreshSpaces(await _sharing.renameSpace(spaceId, valid));
  }

  /// Joins the space of an invitation; returns its id.
  Future<Result<String, Failure>> join(String token) async {
    final joined = await _sharing.acceptInvitation(token);
    if (joined case Ok(:final value)) {
      final refreshed = await _spaces.refresh();
      if (refreshed case Err(:final failure)) return Err(failure);
      return Ok(value);
    }
    return joined;
  }

  /// Leaves a shared space.
  Future<Result<void, Failure>> leave(String spaceId) async =>
      await _thenRefreshSpaces(await _sharing.leaveSpace(spaceId));

  /// Runs [change] on [spaceId], then refreshes its members, requests and
  /// visibilities, and the spaces (a request may change a space).
  Future<Result<void, Failure>> inSpace(
    String spaceId,
    Future<Result<void, Failure>> Function(SharingRepository sharing) change,
  ) async {
    final changed = await change(_sharing);
    if (changed case Err()) return changed;
    final refreshed = await _sharing.refresh(spaceId);
    if (refreshed case Err()) return refreshed;
    return await _spaces.refresh();
  }

  Future<Result<void, Failure>> _thenRefreshSpaces(
    Result<void, Failure> result,
  ) async => switch (result) {
    Ok() => await _spaces.refresh(),
    Err() => result,
  };
}
