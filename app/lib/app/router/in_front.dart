import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Whether the page of [context] is what the user looks at: nothing covers it,
/// and no gesture has just opened another one, that only shows in the next
/// frame.
bool isInFront(BuildContext context) {
  final shown = GoRouter.of(context).routerDelegate.currentConfiguration;
  // GoRouterState.of(context) would give the key too, but it never returns for
  // a page that is leaving its tab, and the app freezes.
  return switch (ModalRoute.of(context)?.settings) {
    Page<Object?>(:final key) =>
      key == shown.lastOrNull?.pageKey && _isOnTop(context),
    _ => false,
  };
}

/// Whether no page, sheet or dialog shows above the one of [context], in its
/// own navigator or in those around it.
bool _isOnTop(BuildContext context) {
  final route = ModalRoute.of(context);
  return route == null || route.isCurrent && _isOnTop(route.navigator!.context);
}
