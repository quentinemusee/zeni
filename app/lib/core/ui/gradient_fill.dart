import 'package:material_ui/material_ui.dart';

/// Fills [path] with [colors], from the top of [bounds] to its bottom; nothing
/// shows outside [bounds].
///
/// Without Vulkan, a phone may only know the gradient of a rectangle that it
/// covers from edge to edge, and leaves any other one out. The path is thus
/// cut out of such a rectangle.
void fillWithGradient(
  Canvas canvas,
  Path path, {
  required Rect bounds,
  required List<Color> colors,
}) {
  final gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
  );
  canvas
    ..save()
    ..clipPath(path)
    ..drawRect(bounds, Paint()..shader = gradient.createShader(bounds))
    ..restore();
}
