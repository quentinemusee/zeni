import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/in_front.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/notifications/presentation/notification_tile.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/notifications/presentation/open_notification.dart';

/// What happened lately, what is new first; each line opens what it is about.
class ActivityPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({this.open, super.key});

  /// The notification the user comes from, to open as well.
  final String? open;

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  /// What the user sees for the first time: it stays apart until they leave
  /// the page.
  final _new = <String>{};

  /// Whether the notification to open is still on its way.
  bool _isOpening = false;

  @override
  void initState() {
    super.initState();
    // Listens only while the page is on the screen: what arrives behind
    // another one stays new.
    ref.listenManual(
      inboxProvider,
      (_, inbox) => _see(inbox.value ?? const []),
      fireImmediately: true,
    );
    unawaited(_open());
  }

  @override
  void didUpdateWidget(ActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open != oldWidget.open) unawaited(_open());
  }

  /// Opens the notification the user comes from, unless they have moved on by
  /// the time it is there.
  Future<void> _open() async {
    final id = widget.open;
    if (id == null) return;
    _isOpening = true;
    final notification = await fetchNotification(
      ProviderScope.containerOf(context, listen: false),
      id,
    );
    if (!mounted || widget.open != id) return;
    setState(() => _isOpening = false);
    if (notification != null && isInFront(context)) {
      await openNotification(context, ref, notification);
    }
  }

  /// What shows is read, here and in the status bar. Without a network the
  /// phone remembers it, when the server takes it late; else it stays unread
  /// until the next sync brings the inbox here again.
  void _see(List<AppNotification> inbox) {
    unawaited(ref.read(pushesProvider).clear());
    final unread = inbox.where((notification) => !notification.isRead);
    if (unread.isEmpty) return;
    _new.addAll(unread.map((notification) => notification.id));
    final until = unread.first.createdAt;
    final repository = ref.read(notificationsRepositoryProvider);
    unawaited(
      ref
          .read(lateChangesProvider.notifier)
          .make(ReadChange(until), attempt: () => repository.markRead(until)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final inbox = ref.watch(inboxProvider).value;
    final recent = [...?inbox?.where((n) => _new.contains(n.id))];
    final earlier = [...?inbox?.where((n) => !_new.contains(n.id))];
    void chooseAlerts() => unawaited(const AlertsRoute().push<void>(context));

    return Scaffold(
      appBar: AppBar(
        bottom: _isOpening
            ? const PreferredSize(
                preferredSize: Size.zero,
                child: LinearProgressIndicator(),
              )
            : null,
        title: Text(l10n.activityTitle),
        actions: [
          IconButton(
            tooltip: l10n.activityChooseAlerts,
            icon: const Icon(Icons.tune),
            onPressed: chooseAlerts,
          ),
        ],
      ),
      body: RefreshPlaceholders(
        onRefresh: ref.read(appSyncProvider.notifier).refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (inbox != null && inbox.isEmpty)
              EmptyState(
                icon: Icons.notifications_none,
                title: l10n.activityEmpty,
                text: l10n.activityEmptyText,
                action: l10n.activityChooseAlerts,
                onAction: chooseAlerts,
              ),
            for (final (title, notifications) in [
              (l10n.activityNew, recent),
              (l10n.activityEarlier, earlier),
            ])
              if (notifications.isNotEmpty) ...[
                if (recent.isNotEmpty)
                  SectionHeader(
                    title: title,
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                  ),
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    children: [
                      for (final notification in notifications)
                        NotificationTile(
                          key: ValueKey(notification.id),
                          notification: notification,
                        ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}
