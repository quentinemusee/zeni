import 'package:material_ui/material_ui.dart';

/// For `paints..everything`: gradients only fill rectangles, as those are the
/// only ones that each phone can paint. See `fillWithGradient`.
bool gradientsFillRectangles(Symbol method, List<dynamic> arguments) =>
    method == #drawRect ||
    arguments.whereType<Paint>().every((paint) => paint.shader == null);
