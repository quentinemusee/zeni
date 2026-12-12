import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/usecases/watch_personal_space.dart';

part 'spaces_providers.g.dart';

/// The user's personal space, or `null` until synced.
@riverpod
Stream<Space?> personalSpace(Ref ref) =>
    WatchPersonalSpace(ref.watch(spacesRepositoryProvider))();
