import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';

/// Tells that what the screens show may be out of date, from a sync that
/// fails until the next one that works.
class SyncNotice extends ConsumerWidget {
  /// Creates the notice.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:failure, :running) = ref.watch(
      appSyncProvider.select(
        (sync) => (failure: sync.failure, running: sync.running),
      ),
    );
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Durations.medium2,
      curve: Curves.easeInOutCubicEmphasized,
      alignment: Alignment.topCenter,
      child: failure == null
          ? const SizedBox(width: double.infinity)
          : _Notice(failure: failure, running: running),
    );
  }
}

class _Notice extends ConsumerWidget {
  const new({required this.failure, required this.running});

  final Failure failure;
  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSecondaryContainer;
    return Semantics(
      container: true,
      liveRegion: true,
      child: ColoredBox(
        color: theme.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Icon(Icons.cloud_off_outlined, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.failureMessage(failure),
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
              const SizedBox(width: 8),
              if (running)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: color),
                  onPressed: () =>
                      unawaited(ref.read(appSyncProvider.notifier).refresh()),
                  child: Text(l10n.retry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
