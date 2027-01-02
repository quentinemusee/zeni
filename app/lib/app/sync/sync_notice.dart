import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/phone_bars.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/late_changes/presentation/waiting_sheet.dart';

/// Tells below every page that what it shows may be out of date, from a sync
/// that fails until the next one that works.
class SyncNotice extends ConsumerWidget {
  /// Creates the strip below [child].
  const new({required this.child, super.key});

  /// The pages.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:failure, :running) = ref.watch(
      appSyncProvider.select(
        (sync) => (failure: sync.failure, running: sync.running),
      ),
    );
    final screen = MediaQuery.of(context);
    // The keyboard leaves no room for it.
    final shown = failure != null && screen.viewInsets.bottom == 0;
    return Column(
      children: [
        Expanded(
          child: MediaQuery(
            // The strip then stands between the pages and the edge.
            data: shown
                ? screen
                      .removePadding(removeBottom: true)
                      .removeViewPadding(removeBottom: true)
                : screen,
            child: child,
          ),
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Durations.medium2,
          curve: Curves.easeInOutCubicEmphasized,
          alignment: Alignment.topCenter,
          child: shown
              ? _Strip(failure: failure, running: running)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// What went wrong, as the server or the code said it: for the testers of
/// the development app only, to report it. Never translated.
String? _reason(Failure failure) {
  if (!AppConfig.isDev || failure is! UnexpectedFailure) return null;
  final reason = switch (failure.error) {
    PostgrestException(:final code, :final message) => [
      ?code,
      message,
    ].join(' '),
    final error => error.toString(),
  };
  return reason.length > 200 ? reason.substring(0, 200) : reason;
}

class _Strip extends ConsumerWidget {
  const new({required this.failure, required this.running});

  final Failure failure;
  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSecondaryContainer;
    final date = ref.watch(lastSyncProvider).value;
    final waiting = ref.watch(
      waitingListProvider.select((changes) => changes.length),
    );
    return PhoneBars(
      behindButtons: theme.colorScheme.secondaryContainer,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Material(
          color: theme.colorScheme.secondaryContainer,
          child: SafeArea(
            top: false,
            // Large letters must leave room for the page itself, as those of
            // the navigation bar do.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined, size: 20, color: color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            failure is NetworkFailure
                                ? l10n.offlineTitle
                                : l10n.syncFailedTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: color,
                            ),
                          ),
                          if (date != null)
                            Text(
                              l10n.formatDataDate(
                                date,
                                ref.watch(clockProvider),
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: color,
                              ),
                            ),
                          if (_reason(failure) case final reason?)
                            Text(
                              reason,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: color,
                              ),
                            ),
                          if (waiting > 0)
                            _Waiting(count: waiting, color: color),
                        ],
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
                        onPressed: () => unawaited(
                          ref.read(appSyncProvider.notifier).refresh(),
                        ),
                        child: Text(l10n.retry),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How many changes the phone keeps; a tap lists them.
class _Waiting extends StatelessWidget {
  const new({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        // The strip stands outside the pages: the sheet opens above them.
        final pages = rootNavigatorKey.currentContext;
        if (pages != null) unawaited(showWaitingChanges(pages));
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(waitingIcon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                context.l10n.waitingCount(count),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
