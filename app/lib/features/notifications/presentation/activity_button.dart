import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';

/// The way to what happened lately, with a dot while something is new.
class ActivityButton extends ConsumerWidget {
  /// Creates the button.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The server may not have told anything about alerts yet.
    final ready = ref.watch(
      alertSettingsProvider.select((settings) => settings.value != null),
    );
    if (!ready) return const SizedBox.shrink();
    final unread = ref.watch(unreadCountProvider);
    return IconButton(
      tooltip: context.l10n.activityUnread(unread),
      icon: Badge(
        isLabelVisible: unread > 0,
        smallSize: 8,
        child: const Icon(Icons.notifications_outlined),
      ),
      onPressed: () => unawaited(openInTab(context, const ActivityRoute())),
    );
  }
}
