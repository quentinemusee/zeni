import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// [color] as an icon shows on an opaque [background]: darker or lighter when
/// their contrast is too low.
Color visibleOn(Color background, Color color) {
  final back = background.computeLuminance();
  double contrast(Color color) {
    final front = color.computeLuminance();
    return (max(front, back) + 0.05) / (min(front, back) + 0.05);
  }

  // Black and white stand out as much on a background of this luminance.
  final far = back > 0.18 ? Colors.black : Colors.white;
  var visible = color;
  // An icon needs 3 (WCAG 1.4.11); a little more, for the rounded colors.
  for (var part = 0.05; contrast(visible) < 3.2; part += 0.05) {
    visible = Color.lerp(color, far, part)!;
  }
  return visible;
}
