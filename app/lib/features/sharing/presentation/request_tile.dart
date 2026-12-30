import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';

/// A change of the group shown, who asked for it, and what the user can do
/// about it: answer, give up or undo.
class RequestTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.request, super.key});

  /// The change.
  final SpaceRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final me = ref.watch(authUserIdProvider);
    final busy = ref.watch(sharingControllerProvider).isLoading;
    final members =
        ref.watch(spaceMembersProvider(request.spaceId)).value ?? const [];
    final author = members
        .where((member) => member.userId == request.createdBy)
        .firstOrNull;

    VoidCallback? change(
      Future<Result<void, Failure>> Function(SharingRepository sharing) action,
    ) => busy
        ? null
        : () async {
            if (ReadOnly.refuses(context)) return;
            await ref.read(sharingControllerProvider.notifier).change(action);
          };

    final actions = [
      if (me != null && request.awaits(me)) ...[
        IconButton(
          tooltip: l10n.requestRefuse,
          icon: const Icon(Icons.close),
          onPressed: change((s) => s.respond(request.id, accept: false)),
        ),
        IconButton(
          tooltip: l10n.requestAccept,
          icon: const Icon(Icons.check),
          onPressed: change((s) => s.respond(request.id, accept: true)),
        ),
      ],
      if (request.status == SpaceRequestStatus.pending &&
          request.createdBy == me)
        TextButton(
          onPressed: change((s) => s.cancel(request.id)),
          child: Text(l10n.requestCancel),
        ),
      if (me != null && request.canBeRevertedBy(me))
        TextButton(
          onPressed: change((s) => s.revert(request.id)),
          child: Text(l10n.requestUndo),
        ),
    ];
    return ActionTile(
      title: RequestText(request: request),
      subtitle: Text(
        l10n.requestBy(
          author?.displayName ?? l10n.requestFormerMember,
          requestStatusLabel(l10n, request.status),
          l10n.formatShortDate(request.createdAt),
        ),
      ),
      trailing: actions.isEmpty ? null : Wrap(spacing: 4, children: actions),
    );
  }
}
