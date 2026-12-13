import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/usecases/watch_personal_space.dart';

part 'spaces_providers.g.dart';

/// The user's personal space, or `null` until synced.
@riverpod
Stream<Space?> personalSpace(Ref ref) =>
    WatchPersonalSpace(ref.watch(spacesRepositoryProvider))();

/// Every space of the user, the personal one first, then by name.
@riverpod
Stream<List<Space>> spaces(Ref ref) => ref
    .watch(spacesRepositoryProvider)
    .watchSpaces()
    .map(
      (spaces) => [...spaces]
        ..sort((a, b) {
          if (a.isPersonal != b.isPersonal) return a.isPersonal ? -1 : 1;
          return (a.name ?? '').toLowerCase().compareTo(
            (b.name ?? '').toLowerCase(),
          );
        }),
    );

/// The id of the space the user chose to show, remembered across launches.
@Riverpod(keepAlive: true)
class SelectedSpaceId extends _$SelectedSpaceId {
  @override
  String? build() {
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    try {
      final stored = await ref.read(selectedSpaceStoreProvider).read();
      if (stored != null && state == null) state = stored;
    } on Object {
      // Nothing remembered: the personal space shows.
    }
  }

  /// Shows [spaceId].
  void select(String spaceId) {
    state = spaceId;
    unawaited(
      ref.read(selectedSpaceStoreProvider).write(spaceId).catchError((_) {}),
    );
  }
}

/// The space shown: the one chosen if the user is still a member, else the
/// personal space; `null` until synced.
@riverpod
Stream<Space?> currentSpace(Ref ref) {
  final selected = ref.watch(selectedSpaceIdProvider);
  return ref
      .watch(spacesRepositoryProvider)
      .watchSpaces()
      .map(
        (spaces) =>
            spaces.where((space) => space.id == selected).firstOrNull ??
            spaces.where((space) => space.isPersonal).firstOrNull,
      );
}
