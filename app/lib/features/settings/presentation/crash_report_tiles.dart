import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/settings/presentation/crash_reporting.dart';

/// Lets the reports of crashes leave the phone, or not.
class CrashReportsTile extends ConsumerWidget {
  /// Creates the switch.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const Icon(Icons.bug_report_outlined),
      title: Text(l10n.crashReports),
      subtitle: Text(l10n.crashReportsHint),
      value: ref.watch(crashReportingProvider).value == CrashReportStatus.on,
      onChanged: (on) =>
          unawaited(ref.read(crashReportingProvider.notifier).turn(on: on)),
    );
  }
}

/// Asks to send the reports, the first time that there is one.
class CrashOfferTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final reporting = ref.read(crashReportingProvider.notifier);
    return ActionTile(
      leading: Icon(Icons.bug_report_outlined, color: context.zeniColors.amber),
      title: Text(l10n.crashOffer),
      subtitle: Text(l10n.crashOfferText),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.crashOfferDecline,
            icon: const Icon(Icons.close),
            onPressed: () => unawaited(reporting.turn(on: false)),
          ),
          TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await reporting.turn(on: true);
              showMessageOn(messenger, l10n.crashOfferThanks);
            },
            child: Text(l10n.crashOfferSend),
          ),
        ],
      ),
    );
  }
}
