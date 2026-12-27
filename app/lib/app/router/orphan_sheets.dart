import 'package:flutter/widgets.dart';

/// Takes the sheets and the dialogs away along with the page they were opened
/// on.
///
/// The navigator does it, but for those opened while another page was leaving
/// above that one: it ties them to the page that leaves, which they outlive.
/// The user would end up on a sheet without any page.
class OrphanSheets extends NavigatorObserver {
  /// The page each sheet or dialog was opened on.
  final _pages = <Route<Object?>, Route<Object?>>{};

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    // The previous one is the first below that is not leaving.
    if (route.settings is Page || previousRoute == null) return;
    _pages[route] = _pages[previousRoute] ?? previousRoute;
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) =>
      _leave(route);

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) =>
      _leave(route);

  void _leave(Route<Object?> route) {
    _pages.remove(route);
    final sheets = [
      for (final MapEntry(key: sheet, value: page) in _pages.entries)
        if (page == route) sheet,
    ];
    if (sheets.isEmpty) return;
    // The navigator is not done yet, and takes most of them away by itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final sheet in sheets) {
        if (sheet.isActive) sheet.navigator?.removeRoute(sheet);
      }
    });
  }
}
