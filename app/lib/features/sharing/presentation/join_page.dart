import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'join_page.g.dart';

/// What the invitation with [token] leads to; null when it leads nowhere.
@riverpod
Future<InvitationPreview?> invitationPreview(Ref ref, String token) async =>
    switch (await ref
        .read(sharingRepositoryProvider)
        .previewInvitation(token)) {
      Ok(:final value) => value,
      Err() => null,
    };

/// Shows an invitation and joins its space.
class JoinPage extends ConsumerWidget {
  /// Creates the page.
  const new({required this.token, super.key});

  /// The invitation token, if the link carried one.
  final String? token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final token = this.token == null ? null : invitationToken(this.token!);
    final preview = token == null
        ? const AsyncData<InvitationPreview?>(null)
        : ref.watch(invitationPreviewProvider(token));
    final busy = ref.watch(sharingControllerProvider).isLoading;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.joinTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: switch (preview) {
            AsyncData(value: final invitation?) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.groups_outlined, size: 64),
                const SizedBox(height: 16),
                Text(
                  invitation.isMember
                      ? l10n.joinAlready(invitation.spaceName)
                      : invitation.invitedBy == null
                      ? l10n.joinPromptAnonymous(
                          invitation.spaceName,
                          invitation.memberCount,
                        )
                      : l10n.joinPrompt(
                          invitation.invitedBy!,
                          invitation.spaceName,
                          invitation.memberCount,
                        ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (invitation.isMember) {
                            ref
                                .read(selectedSpaceIdProvider.notifier)
                                .select(invitation.spaceId);
                            const HomeRoute().go(context);
                            return;
                          }
                          final joined = await ref
                              .read(sharingControllerProvider.notifier)
                              .join(token!);
                          if (joined && context.mounted) {
                            const HomeRoute().go(context);
                          }
                        },
                  child: Text(
                    invitation.isMember ? l10n.joinOpen : l10n.joinButton,
                  ),
                ),
              ],
            ),
            AsyncData() ||
            AsyncError() => Text(l10n.joinInvalid, textAlign: TextAlign.center),
            AsyncLoading() => const CircularProgressIndicator(),
          },
        ),
      ),
    );
  }
}
