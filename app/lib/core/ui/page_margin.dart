import 'package:flutter/widgets.dart';

/// The margin of the pages that scroll.
extension PageMargin on EdgeInsets {
  /// This margin for a page that goes on behind the navigation bar of the
  /// phone: its end still comes above the bar.
  ///
  /// Above the tabs there is nothing to add, they already stand there.
  EdgeInsets aboveNavigationBar(BuildContext context) =>
      copyWith(bottom: bottom + MediaQuery.paddingOf(context).bottom);
}
