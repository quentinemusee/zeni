import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'join_page.g.dart';

/// What the invitation with [token] leads to.
@riverpod
Future<Result<InvitationPreview, Failure>> invitationPreview(
  Ref ref,
  String token,
) => ref.read(sharingRepositoryProvider).previewInvitation(token);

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
        ? const AsyncData<Result<InvitationPreview, Failure>>(
            Err(NotFoundFailure()),
          )
        : ref.watch(invitationPreviewProvider(token));
    final busy = ref.watch(sharingControllerProvider).isLoading;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? null
            : CloseButton(onPressed: () => const HomeRoute().go(context)),
        title: Text(l10n.joinTitle),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: switch (preview) {
            // Another try after a failure.
            AsyncValue(isLoading: true) => const CircularProgressIndicator(),
            AsyncData(value: Ok(value: final invitation)) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: const Icon(Icons.groups_outlined, size: 44),
                ),
                const SizedBox(height: 24),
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
                          if (ReadOnly.refuses(context)) return;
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
            AsyncData(value: Err(failure: NotFoundFailure())) => EmptyState(
              icon: Icons.link_off,
              title: l10n.joinInvalid,
              text: l10n.joinInvalidHelp,
            ),
            // The invitation may still be good.
            AsyncData(value: Err(:final failure)) => EmptyState(
              icon: Icons.cloud_off,
              title: l10n.failureMessage(failure),
              action: l10n.retry,
              onAction: () => ref.invalidate(invitationPreviewProvider(token!)),
            ),
            _ => const CircularProgressIndicator(),
          },
        ),
      ),
    );
  }
}
