import 'package:flutter/widgets.dart';

/// Whether nothing covers the page of [context]: no other page, sheet or
/// dialog, in its own navigator or in those around it.
bool isInFront(BuildContext context) {
  final route = ModalRoute.of(context);
  return route == null ||
      route.isCurrent && isInFront(route.navigator!.context);
}
