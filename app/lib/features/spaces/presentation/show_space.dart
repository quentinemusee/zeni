import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Shows the space [id], that something outside the pages leads to; returns
/// whether the user is still one of its members.
Future<bool> showSpace(ProviderContainer container, String id) async {
  final spaces = await container
      .read(spacesRepositoryProvider)
      .watchSpaces()
      .first;
  if (!spaces.any((space) => space.id == id)) return false;
  final shown = await container.read(currentSpaceProvider.future);
  if (shown?.id != id) {
    container.read(selectedSpaceIdProvider.notifier).select(id);
    // What follows reads the new space.
    await container.read(currentSpaceProvider.future);
  }
  return true;
}
