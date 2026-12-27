import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/notifications/presentation/phone_alerts.dart';

/// Offers, once, to show the alerts on the phone.
class AlertsOfferTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final answered = ref.read(alertsOfferAnsweredProvider.notifier);
    Future<void> turnOn() async {
      await ref.read(phoneAlertsProvider.notifier).ask();
      answered.done();
    }

    return ActionTile(
      leading: Icon(
        Icons.notifications_active_outlined,
        color: context.zeniColors.jade,
      ),
      title: Text(l10n.alertsOffer),
      subtitle: Text(l10n.alertsOfferText),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.alertsOfferDecline,
            icon: const Icon(Icons.close),
            onPressed: answered.done,
          ),
          TextButton(
            onPressed: () => unawaited(turnOn()),
            child: Text(l10n.alertsTurnOn),
          ),
        ],
      ),
      onTap: () => unawaited(turnOn()),
    );
  }
}

/// Tells that the phone does not show the alerts, with the way to change it.
class PhoneAlertsNotice extends ConsumerWidget {
  /// Creates the notice.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(phoneAlertsProvider).value != PushStatus.off) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    void turnOn() => unawaited(ref.read(phoneAlertsProvider.notifier).ask());
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ActionTile(
        leading: Icon(
          Icons.notifications_off_outlined,
          color: context.zeniColors.amber,
        ),
        title: Text(l10n.alertsPhoneOff),
        subtitle: Text(l10n.alertsPhoneOffHint),
        trailing: TextButton(onPressed: turnOn, child: Text(l10n.alertsTurnOn)),
        onTap: turnOn,
      ),
    );
  }
}
