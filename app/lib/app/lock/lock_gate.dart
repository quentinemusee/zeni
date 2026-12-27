import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/brand_layout.dart';

/// Hides the pages while the app is locked. They stay as they were, and what
/// they were doing goes on: nothing is lost once the app is open again.
class LockGate extends ConsumerStatefulWidget {
  /// Creates the gate, above every route.
  const new({required this.child, super.key});

  /// The pages of the app.
  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  /// Whether going back means something for the pages.
  bool _pagesGoBack = false;

  /// Whether the launch image of the phone still covers everything.
  bool _launching = true;

  /// What the keys of a keyboard reach while the pages show, and while the
  /// lock hides them.
  final _pages = FocusScopeNode(debugLabel: 'Pages');
  final _lock = FocusScopeNode(debugLabel: 'Lock');

  bool get _open => ref.read(appLockProvider).showsPages;

  @override
  void initState() {
    super.initState();
    _giveKeys();
    WidgetsBinding.instance
      // Before the router does: the first one answers the back button.
      ..addObserver(this)
      // The launch image stays until it is known what to show.
      ..deferFirstFrame();
  }

  @override
  void dispose() {
    _endLaunch();
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    _lock.dispose();
    super.dispose();
  }

  /// Gives the keys to what is about to show. The pages find back the field or
  /// the button that had them.
  void _giveKeys() {
    _pages.canRequestFocus = _open;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (_open ? _pages : _lock).requestFocus();
    });
  }

  void _endLaunch() {
    if (!_launching) return;
    _launching = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  /// Leaves the app rather than the page behind the lock.
  @override
  Future<bool> didPopRoute() async {
    if (_open) return false;
    unawaited(SystemNavigator.pop());
    return true;
  }

  bool _onNavigation(NavigationNotification notification) {
    _pagesGoBack = notification.canHandlePop;
    // Android itself goes back while the app is locked.
    return !_open;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appLockProvider.select((lock) => lock.showsPages), (_, open) {
      unawaited(SystemNavigator.setFrameworkHandlesBack(open && _pagesGoBack));
      _giveKeys();
    });
    final lock = ref.watch(appLockProvider);
    final open = lock.showsPages;
    // What is being built is then the first thing to show.
    if (lock != LockStatus.unknown) _endLaunch();
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: !open,
          child: TickerMode(
            enabled: open,
            child: FocusScope.withExternalFocusNode(
              focusScopeNode: _pages,
              child: NotificationListener<NavigationNotification>(
                onNotification: _onNavigation,
                child: widget.child,
              ),
            ),
          ),
        ),
        if (!open)
          FocusScope.withExternalFocusNode(
            focusScopeNode: _lock,
            child: Material(
              // Nothing yet under the launch image.
              child: lock == LockStatus.locked ? const _LockPage() : null,
            ),
          ),
      ],
    );
  }
}

class _LockPage extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return BrandLayout(
      text: l10n.lockText,
      actions: [
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: ref.read(appLockProvider.notifier).unlock,
          icon: const Icon(Icons.lock_open),
          label: Text(l10n.lockUnlock),
        ),
      ],
    );
  }
}
