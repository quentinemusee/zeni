import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';

/// Turns the lock of the app on or off.
class LockTile extends ConsumerWidget {
  /// Creates the switch.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const Icon(Icons.lock_outline),
      title: Text(l10n.lockSetting),
      subtitle: Text(l10n.lockSettingHint),
      value: ref.watch(appLockProvider) != LockStatus.off,
      onChanged: (on) async {
        final messenger = ScaffoldMessenger.of(context);
        final result = await ref.read(appLockProvider.notifier).change(on: on);
        if (on && result == DeviceAuthResult.unavailable) {
          showMessageOn(messenger, l10n.lockUnavailable);
        }
      },
    );
  }
}
