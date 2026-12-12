import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// The spaces the signed-in user is a member of, read from the local cache.
abstract interface class SpacesRepository {
  /// Emits the cached spaces each time they change.
  Stream<List<Space>> watchSpaces();

  /// Fetches the user's spaces from the server into the cache.
  Future<Result<void, Failure>> refresh();
}
