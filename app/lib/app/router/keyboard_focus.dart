import 'package:flutter/widgets.dart';

/// Moves the focus of a keyboard among what shows, and brings it into view.
///
/// Flutter leaves the covered pages out, but not their buttons: a key would
/// press one that nobody sees, or fail on a page that has never shown.
class KeyboardFocus extends ReadingOrderTraversalPolicy {
  /// Creates the policy, for all the pages of the app.
  new() : super(requestFocusCallback: _focus);

  @override
  bool next(FocusNode currentNode) {
    _leaveCoveredPagesOut();
    return super.next(currentNode);
  }

  @override
  bool previous(FocusNode currentNode) {
    _leaveCoveredPagesOut();
    return super.previous(currentNode);
  }

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    _leaveCoveredPagesOut();
    return super.inDirection(currentNode, direction);
  }

  static void _leaveCoveredPagesOut() {
    final scopes = FocusManager.instance.rootScope.descendants
        .whereType<FocusScopeNode>();
    for (final scope in scopes) {
      final page = ModalRoute.of(scope.context!);
      if (page != null) scope.descendantsAreTraversable = page.isCurrent;
    }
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
