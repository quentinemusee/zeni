import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_updates.dart';
import 'package:zeni/features/home_widget/presentation/widget_amounts.dart';

/// Has the phone put the widget on its home screen, or tells how to do it.
Future<void> addHomeWidget(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = context.l10n.widgetByHand;
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await container.read(homeWidgetProvider).add()) {
    showMessageOn(messenger, text);
  }
}

/// Offers the widget to who has not put it on the home screen yet.
class HomeWidgetTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (ref.watch(homeWidgetUpdatesProvider).value ?? true) {
      return const SizedBox.shrink();
    }
    return ListTile(
      leading: const Icon(Icons.widgets_outlined),
      title: Text(l10n.widgetTile),
      subtitle: Text(l10n.widgetTileHint),
      onTap: () => unawaited(addHomeWidget(context)),
    );
  }
}

/// Lets the widget show the amounts although the app locks, or not.
class WidgetAmountsTile extends ConsumerWidget {
  /// Creates the switch.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const Icon(Icons.widgets_outlined),
      title: Text(l10n.widgetAmounts),
      subtitle: Text(l10n.widgetAmountsHint),
      value: ref.watch(widgetAmountsProvider) == WidgetAmountsChoice.shown,
      onChanged: (show) => unawaited(
        ref.read(widgetAmountsProvider.notifier).choose(show: show),
      ),
    );
  }
}

/// Asks once, when the widget hides the amounts because the app locks, whether
/// to show them all the same.
class WidgetAmountsOfferTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final amounts = ref.read(widgetAmountsProvider.notifier);
    return ActionTile(
      leading: Icon(Icons.widgets_outlined, color: context.zeniColors.indigo),
      title: Text(l10n.widgetOffer),
      subtitle: Text(l10n.widgetOfferText),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.crashOfferDecline,
            icon: const Icon(Icons.close),
            onPressed: () => unawaited(amounts.choose(show: false)),
          ),
          TextButton(
            onPressed: () => unawaited(amounts.choose(show: true)),
            child: Text(l10n.widgetOfferShow),
          ),
        ],
      ),
    );
  }
}
