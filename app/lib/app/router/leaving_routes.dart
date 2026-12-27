import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'leaving_routes.g.dart';

/// The pages, sheets and dialogs above the tabs that are on their way out.
///
/// A sheet or a dialog belongs to the page right under it, even to one that is
/// leaving. It then outlives it: the pages that follow do not take it away,
/// and going back ends on a sheet without any page. So what opens without a
/// gesture waits for [gone] first. Behind the lock, where nothing moves, that
/// is once the app is open again.
class LeavingRoutes extends NavigatorObserver {
  final _leaving = <TransitionRoute<Object?>>{};

  /// Completes once everything that was leaving is gone.
  Future<void> gone() async {
    while (_leaving.isNotEmpty) {
      await _leaving.first.completed;
    }
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) =>
      _follow(route);

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) =>
      _follow(route);

  void _follow(Route<Object?> route) {
    if (route is! TransitionRoute<Object?>) return;
    _leaving.add(route);
    unawaited(route.completed.whenComplete(() => _leaving.remove(route)));
  }
}

/// Follows the navigator above the tabs.
@Riverpod(keepAlive: true)
LeavingRoutes leavingRoutes(Ref ref) => LeavingRoutes();
