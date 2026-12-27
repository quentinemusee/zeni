import 'package:flutter/widgets.dart';

/// Closes the page, the sheet or the dialog of [context], with [result], once
/// what it asked for is done, along with what was opened above it meanwhile.
///
/// Nothing happens when the user has closed it before the answer: the
/// navigator would close what is below, or go back to the first tab.
void closePage<T extends Object?>(BuildContext context, [T? result]) {
  final page = ModalRoute.of(context);
  if (page == null || !page.isActive) return;
  Navigator.of(context)
    ..popUntil((route) => route == page)
    ..maybePop(result);
}
