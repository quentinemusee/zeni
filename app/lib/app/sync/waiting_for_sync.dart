import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/loading_placeholders.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';

/// What a screen shows until the figures of the server are in the cache: that
/// they are coming, or why they are not and a way to try again.
class WaitingForSync extends ConsumerWidget {
  /// Creates the state.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sync = ref.watch(appSyncProvider);
    final month = ref.watch(budgetsControllerProvider);
    final totals = ref.watch(totalsRefresherProvider);
    final failure = switch (month) {
      _ when sync.running || month.isLoading => null,
      AsyncError(error: final Failure failure) => failure,
      _ => sync.failure ?? totals,
    };
    return failure == null
        // The shape of what comes: a figure, and what it is made of.
        ? const SizedBox(
            height: 304,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PlaceholderBlock(width: 96),
                SizedBox(height: 16),
                PlaceholderBlock(width: 176, height: 40),
                SizedBox(height: 28),
                PlaceholderBlock(width: 240),
                SizedBox(height: 12),
                PlaceholderBlock(width: 200),
              ],
            ),
          )
        : EmptyState(
            icon: Icons.cloud_off_outlined,
            title: l10n.failureMessage(failure),
            action: l10n.retry,
            onAction: () =>
                unawaited(ref.read(appSyncProvider.notifier).refresh()),
          );
  }
}
