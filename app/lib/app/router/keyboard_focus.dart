import 'package:flutter/widgets.dart';

/// Moves the focus of a keyboard among what shows, and brings it into view.
///
/// Flutter leaves the covered pages out, but not their buttons: a key would
/// press one that nobody sees, or fail on a page that has never shown.
class KeyboardFocus extends ReadingOrderTraversalPolicy {
  /// Creates the policy, for all the pages of the app.
  new() : super(requestFocusCallback: _focus);

  @override
  bool next(FocusNode currentNode) => super.next(_startOf(currentNode));

  @override
  bool previous(FocusNode currentNode) => super.previous(_startOf(currentNode));

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) =>
      super.inDirection(_startOf(currentNode), direction);

  /// Leaves the covered pages out, and tells where the focus moves from: the
  /// page on top when [node] is in one of them. The focus stays there when a
  /// page of a tab opens along with the one that covers it.
  static FocusNode _startOf(FocusNode node) {
    final scopes = FocusManager.instance.rootScope.descendants
        .whereType<FocusScopeNode>();
    FocusScopeNode? top;
    for (final scope in scopes) {
      final page = ModalRoute.of(scope.context!);
      if (page == null) continue;
      scope.descendantsAreTraversable = page.isCurrent;
      // What a page holds comes before the page itself.
      if (page.isCurrent) top = scope;
    }
    final isCovered =
        top != null &&
        node != top &&
        !node.ancestors.contains(top) &&
        // The lock is above the pages, and in none of them.
        ModalRoute.of(node.context!) != null;
    return isCovered ? top : node;
  }

  /// Flutter only scrolls one way: what a finger has scrolled past would take
  /// the focus out of sight.
  static void _focus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    node.requestFocus();
    for (final side in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(node.context!, alignmentPolicy: side);
    }
  }
}
