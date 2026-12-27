import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/home_widget/data/widget_figures.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_reader.dart';
import 'package:zeni/features/home_widget/presentation/widget_amounts.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'home_widget_updates.g.dart';

/// Whether the user put the widget on the home screen. As long as it is there,
/// it shows what the app knows, and hides what the app hides.
@Riverpod(keepAlive: true)
class HomeWidgetUpdates extends _$HomeWidgetUpdates {
  /// Changes come in bunches: one update, once they are all there, is enough.
  static const _bunch = Duration(milliseconds: 300);

  StreamSubscription<void>? _figures;
  Timer? _soon;

  /// One update at a time.
  Future<void> _work = Future.value();

  /// What the widget shows, when this launch of the app gave it.
  String? _shown;

  @override
  Future<bool> build() {
    final widget = ref.watch(homeWidgetProvider)..onRefresh(refresh);
    // It may have come or gone while the app was away.
    final life = AppLifecycleListener(onResume: _look);
    void plan(Object? _, Object? _) => _plan();
    ref
      ..onDispose(life.dispose)
      ..onDispose(() => _soon?.cancel())
      ..onDispose(() => unawaited(_figures?.cancel()))
      ..listen(widgetFiguresProvider, (_, figures) {
        unawaited(_figures?.cancel());
        _figures = figures.changes().listen((_) => _plan());
        _plan();
      }, fireImmediately: true)
      ..listen(appLockProvider, plan)
      ..listen(amountsHiddenProvider, plan)
      ..listen(widgetAmountsProvider, plan)
      ..listen(translationsProvider, plan)
      ..listen(selectedSpaceIdProvider, (_, _) => _plan());
    listenSelf(plan);
    return widget.isPlaced();
  }

  /// Answers the widget, just placed or old of a few hours: with what the app
  /// knows, then with what the server says.
  Future<void> refresh() async {
    _shown = null;
    state = const AsyncData(true);
    await _update();
    if (!ref.mounted || ref.read(authUserIdProvider) == null) return;
    await ref.read(appSyncProvider.notifier).catchUp();
    if (ref.mounted) await _update();
  }

  Future<void> _look() async {
    final placed = await ref.read(homeWidgetProvider).isPlaced();
    if (ref.mounted) state = AsyncData(placed);
  }

  void _plan() {
    _soon?.cancel();
    _soon = Timer(_bunch, () => unawaited(_update()));
  }

  Future<void> _update() {
    final update = _work.then((_) => ref.mounted ? _show() : null);
    _work = update.then((_) {}, onError: (_) {});
    return update;
  }

  Future<void> _show() async {
    if (state.value != true) {
      // Android forgot what it showed.
      _shown = null;
      return;
    }
    final content = await _read();
    if (content == null || content == _shown || !ref.mounted) return;
    _shown = content;
    await ref.read(homeWidgetProvider).show(content);
  }

  /// What the widget must show now, `null` when a moment more is needed.
  Future<String?> _read() async {
    final l10n = ref.read(translationsProvider);
    if (ref.read(authUserIdProvider) == null) {
      return homeWidgetMessage(l10n.widgetSignedOut);
    }
    final lock = ref.read(appLockProvider);
    final choice = ref.read(widgetAmountsProvider);
    await ref.read(amountsHiddenProvider.notifier).whenRestored();
    if (!ref.mounted ||
        lock == LockStatus.unknown ||
        choice == WidgetAmountsChoice.unknown) {
      return null;
    }
    if (lock != LockStatus.off && choice != WidgetAmountsChoice.shown) {
      return homeWidgetMessage(l10n.widgetLocked);
    }
    final reader = ref.read(homeWidgetReaderProvider);
    try {
      return await reader.read(
        l10n,
        today: ref.read(clockProvider),
        selectedSpaceId: ref.read(selectedSpaceIdProvider),
        amountsHidden: ref.read(amountsHiddenProvider),
      );
    } on Object {
      // The session ended meanwhile, and its cache with it: the next one has
      // its own update.
      if (ref.mounted && ref.read(homeWidgetReaderProvider) == reader) rethrow;
      return null;
    }
  }
}

/// Whether to offer to show the amounts on the widget: it hides them because
/// the app locks, and its user never said anything about it.
@riverpod
bool offersWidgetAmounts(Ref ref) =>
    (ref.watch(homeWidgetUpdatesProvider).value ?? false) &&
    ref.watch(appLockProvider).showsPages &&
    ref.watch(appLockProvider) != LockStatus.off &&
    ref.watch(widgetAmountsProvider) == WidgetAmountsChoice.none;
