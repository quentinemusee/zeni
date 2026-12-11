import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// Emits the user's personal space, or `null` until it is synced.
final class WatchPersonalSpace {
  /// Creates the use case.
  const new(this._spaces);

  final SpacesRepository _spaces;

  /// Starts watching.
  Stream<Space?> call() => _spaces.watchSpaces().map(
    (spaces) => spaces.where((space) => space.isPersonal).firstOrNull,
  );
}
