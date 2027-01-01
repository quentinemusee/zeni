import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

part 'app_lock.g.dart';

/// Where the lock of the app stands.
enum LockStatus {
  /// Whether the app locks is still being read.
  unknown,

  /// The app never locks.
  off,

  /// The app locks when it leaves the screen, and is in use.
  open,

  /// The app locks, and left the screen: nothing shows until its owner
  /// answers.
  away,

  /// The app waits for its owner.
  locked;

  /// Whether the pages can be seen.
  bool get showsPages => this == off || this == open;
}

/// Locks the app at launch and each time it left the screen, until the owner
/// of the phone answers, unless they turned it off in the settings.
@Riverpod(keepAlive: true)
class AppLock extends _$AppLock {
  /// The name, among the local flags, of the choice of doing without the
  /// lock: nothing written means that the app locks.
  static const offFlag = 'app_lock_off';

  /// Whether the app left the screen, and has not been back in front since.
  bool _left = false;

  /// The questions the phone is asking.
  int _questions = 0;

  /// The app must be asked for again when it comes back.
  bool _asksOnReturn = false;

  @override
  LockStatus build() {
    final life = AppLifecycleListener(
      onPause: _leave,
      // Before the first frame, and even if the app never gets the focus: in
      // a split screen it shows without it.
      onShow: _show,
      onResume: _comeBack,
    );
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
      _left = true;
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
    final off = await ref.read(localFlagsProvider).read(offFlag);
    if (!ref.mounted) return;
    if (off) {
      state = LockStatus.off;
    } else if (_signedOut) {
      state = LockStatus.open;
    } else {
      _lock();
    }
  }

  Future<void> _turn({required bool on}) async {
    state = on ? LockStatus.open : LockStatus.off;
    await ref.read(localFlagsProvider).write(offFlag, value: !on);
  }

  void _lock() {
    state = LockStatus.locked;
    unawaited(unlock());
  }

  void _leave() {
    _left = true;
    // The code of the phone can be asked by another screen, above the app:
    // coming back from it is no reason to ask again.
    if (_questions == 0) _asksOnReturn = true;
    if (state != LockStatus.open) return;
    // Hidden from now on: what comes back first draws before it can ask.
    state = LockStatus.away;
  }

  /// The app that comes back asks for its owner, however short it was away:
  /// a phone left on a table is picked up in a second.
  void _show() {
    if (state != LockStatus.away) return;
    if (_signedOut) {
      state = LockStatus.open;
    } else {
      _lock();
    }
  }

  void _comeBack() {
    // The app was only covered, for example by the question itself.
    if (!_left) return;
    _left = false;
    if (state == LockStatus.locked && _asksOnReturn) unawaited(unlock());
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
}
