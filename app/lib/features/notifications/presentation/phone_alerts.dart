import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';

part 'phone_alerts.g.dart';

/// Whether the phone shows the alerts. As long as it does and someone is
/// signed in, the server knows where to send them, and in which language.
@Riverpod(keepAlive: true)
class PhoneAlerts extends _$PhoneAlerts {
  /// Remembers, from one launch to the next, that Firebase knows the phone.
  static const flag = 'phone_alerts';

  /// How long signing out waits for the server to forget the phone.
  static const patience = Duration(seconds: 3);

  /// What the server was told last.
  ({String userId, String language, String address})? _told;

  /// One thing at a time.
  Future<void> _work = Future.value();

  @override
  Future<PushStatus> build() {
    // The settings of Android may have changed meanwhile.
    final life = AppLifecycleListener(onResume: _look);
    // What did not work may work now: then, and after each sync that does.
    final network = ref.watch(networkProvider).changes().listen((_) => _plan());
    listenSelf((_, _) => _plan());
    ref
      ..onDispose(life.dispose)
      ..onDispose(network.cancel)
      ..listen(authUserIdProvider, (_, _) => _plan())
      ..listen(translationsProvider, (_, _) => _plan())
      ..listen(appSyncProvider, (_, sync) {
        if (!sync.running && sync.failure == null) _plan();
      });
    return ref.watch(pushesProvider).status();
  }

  /// Asks the user to let the alerts show.
  Future<void> ask() async {
    final status = await ref.read(pushesProvider).ask();
    if (ref.mounted) state = AsyncData(status);
  }

  /// Has the server forget the phone, while the session can still say it.
  Future<void> forget() async {
    final told = _told;
    if (told == null) return;
    _told = null;
    await ref
        .read(notificationsRepositoryProvider)
        .unregisterPhone(told.address)
        .timeout(patience, onTimeout: () => const Err(NetworkFailure()));
  }

  Future<void> _look() async {
    final status = await ref.read(pushesProvider).status();
    if (!ref.mounted) return;
    state = AsyncData(status);
    _plan();
  }

  void _plan() =>
      _work = _work.whenComplete(() => ref.mounted ? _follow() : null);

  /// Makes Firebase and the server know the phone, or forget it.
  Future<void> _follow() async {
    final pushes = ref.read(pushesProvider);
    final flags = ref.read(localFlagsProvider);
    final userId = ref.read(authUserIdProvider);
    final status = state.value;
    if (status == null) return;
    if (userId == null || status != PushStatus.on) {
      _told = null;
      if (!await flags.read(flag)) return;
      await pushes.clear();
      if (await pushes.unregister()) await flags.write(flag, value: false);
      return;
    }

    final l10n = ref.read(translationsProvider);
    final language = l10n.localeName;
    if (_told?.userId == userId && _told?.language == language) return;
    final repository = ref.read(notificationsRepositoryProvider);
    await flags.write(flag, value: true);
    final address = await pushes.register(
      name: l10n.alertsTitle,
      description: l10n.alertsChannel,
    );
    if (address == null) return;
    final registered = await repository.registerPhone(address, language);
    if (registered.isOk) {
      _told = (userId: userId, language: language, address: address);
    }
  }
}

/// Whether the user has answered the offer to show the alerts on the phone:
/// it only comes once.
@Riverpod(keepAlive: true)
class AlertsOfferAnswered extends _$AlertsOfferAnswered {
  static const _key = 'alerts_offer_answered';

  @override
  bool build() {
    unawaited(_restore());
    // No offer that shows, then leaves.
    return true;
  }

  Future<void> _restore() async {
    if (!await ref.read(localFlagsProvider).read(_key)) state = false;
  }

  /// Puts the offer away.
  void done() {
    state = true;
    unawaited(ref.read(localFlagsProvider).write(_key, value: true));
  }
}

/// Whether to offer to show the alerts on the phone.
@riverpod
bool offersAlerts(Ref ref) =>
    ref.watch(phoneAlertsProvider).value == PushStatus.off &&
    ref.watch(alertSettingsProvider).value != null &&
    !ref.watch(alertsOfferAnsweredProvider);
