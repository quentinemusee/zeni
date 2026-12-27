import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

part 'app_lock.g.dart';

/// Where the lock of the app stands.
enum LockStatus {
  /// Whether the app locks is still being read.
  unknown,

  /// The app never locks.
  off,

  /// The app locks when nobody uses it, and is in use.
  open,

  /// The app waits for its owner.
  locked;

  /// Whether the pages can be seen.
  bool get showsPages => this == off || this == open;
}

/// Locks the app at launch and once it was away for a while, until the owner
/// of the phone answers, for who asked for it in the settings.
@Riverpod(keepAlive: true)
class AppLock extends _$AppLock {
  /// How long the app can stay in the background and still be open.
  static const patience = Duration(minutes: 5);

  /// The name of the setting among the local flags.
  static const flag = 'app_lock';

  /// When the app left the screen; null while it is there.
  DateTime? _leftAt;

  /// The questions the phone is asking.
  int _questions = 0;

  /// The app must be asked for again when it comes back.
  bool _asksOnReturn = false;

  @override
  LockStatus build() {
    final life = AppLifecycleListener(onPause: _leave, onResume: _comeBack);
    ref
      ..onDispose(life.dispose)
      ..listen(authUserIdProvider, (_, userId) {
        // Nothing is left to protect.
        if (userId == null && state == LockStatus.locked) {
          state = LockStatus.open;
        }
      });
    unawaited(_restore());
    return LockStatus.unknown;
  }

  /// Asks the owner of the phone to open the app.
  Future<void> unlock() async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      // Launched, but not on the screen: nothing can be asked yet.
      _leftAt ??= _now();
      _asksOnReturn = true;
      return;
    }
    _asksOnReturn = false;
    final l10n = ref.read(translationsProvider);
    final result = await _ask(l10n.lockUnlockTitle, l10n.lockUnlockReason);
    if (!ref.mounted || state != LockStatus.locked) return;
    switch (result) {
      case DeviceAuthResult.granted:
        state = LockStatus.open;
      case DeviceAuthResult.unavailable:
        // The owner removed the lock of the phone: this one leaves with it.
        await _turn(on: false);
      case DeviceAuthResult.interrupted:
        _asksOnReturn = true;
      case DeviceAuthResult.refused:
    }
  }

  /// Turns the lock on or off, once the owner of the phone agreed.
  Future<DeviceAuthResult> change({required bool on}) async {
    final l10n = ref.read(translationsProvider);
    final result = await _ask(l10n.lockChangeTitle, l10n.lockChangeReason);
    final agreed = switch (result) {
      DeviceAuthResult.granted => true,
      // The lock of the phone is gone, and this one cannot do without it.
      DeviceAuthResult.unavailable => !on,
      DeviceAuthResult.refused || DeviceAuthResult.interrupted => false,
    };
    if (ref.mounted && agreed) await _turn(on: on);
    return result;
  }

  Future<void> _restore() async {
    final on = await ref.read(localFlagsProvider).read(flag);
    if (!ref.mounted) return;
    if (!on) {
      state = LockStatus.off;
    } else if (_signedOut) {
      state = LockStatus.open;
    } else {
      _lock();
    }
  }

  Future<void> _turn({required bool on}) async {
    state = on ? LockStatus.open : LockStatus.off;
    await ref.read(localFlagsProvider).write(flag, value: on);
  }

  void _lock() {
    state = LockStatus.locked;
    unawaited(unlock());
  }

  void _leave() {
    _leftAt = _now();
    // The code of the phone can be asked by another screen, above the app:
    // coming back from it is no reason to ask again.
    if (_questions == 0) _asksOnReturn = true;
  }

  void _comeBack() {
    final leftAt = _leftAt;
    // The app was only covered, for example by the question itself.
    if (leftAt == null) return;
    _leftAt = null;
    switch (state) {
      case LockStatus.locked:
        if (_asksOnReturn) unawaited(unlock());
      case LockStatus.open:
        final away = _now().difference(leftAt);
        // The clock of the phone may have been set back meanwhile.
        if (!_signedOut && (away >= patience || away.isNegative)) _lock();
      case LockStatus.off || LockStatus.unknown:
    }
  }

  Future<DeviceAuthResult> _ask(String title, String reason) async {
    _questions++;
    final result = await ref
        .read(deviceAuthProvider)
        .ask(
          title: title,
          reason: reason,
          cancel: ref.read(translationsProvider).cancel,
        );
    _questions--;
    return result;
  }

  bool get _signedOut => ref.read(authUserIdProvider) == null;

  DateTime _now() {
    ref.invalidate(clockProvider);
    return ref.read(clockProvider);
  }
}
