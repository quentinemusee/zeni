import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/request_tile.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'waiting_requests.g.dart';

/// The changes of [spaceId] the user agreed to, asked for or not, that wait
/// for the other members.
@riverpod
List<SpaceRequest> requestsForOthers(Ref ref, String spaceId) {
  final me = ref.watch(authUserIdProvider);
  if (me == null) return const [];
  return [
    for (final request
        in ref.watch(spaceRequestsProvider(spaceId)).value ??
            const <SpaceRequest>[])
      if (request.status == SpaceRequestStatus.pending && !request.awaits(me))
        request,
  ];
}

/// The changes of the group shown that are not applied yet, among [kinds]:
/// where the user looks for what they asked, with what they can do about it.
/// Nothing when none waits.
class WaitingRequests extends ConsumerWidget {
  /// Creates the section.
  const new({required this.kinds, super.key});

  /// The kinds of changes the page shows.
  final Set<SpaceRequestKind> kinds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final space = ref.watch(currentSpaceProvider).value;
    if (space == null || space.isPersonal) return const SizedBox.shrink();
    final waiting = [
      for (final request
          in ref.watch(spaceRequestsProvider(space.id)).value ??
              const <SpaceRequest>[])
        if (request.status == SpaceRequestStatus.pending &&
            kinds.contains(request.kind))
          request,
    ];
    if (waiting.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: context.l10n.requestsWaiting),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final request in waiting)
                RequestTile(request: request, key: ValueKey(request.id)),
            ],
          ),
        ),
      ],
    );
  }
}
