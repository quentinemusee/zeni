import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The contrast between two opaque colors, from 1 to 21.
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

/// The texts on the screen that are hard to read, with their contrast.
///
/// Unlike `textContrastGuideline`, which guesses both colors from the pixels
/// and mistakes the soft edges of thin letters for their color, this only
/// reads the background there. Disabled texts, drawn half transparent, are
/// left out.
Future<List<String>> hardToRead(WidgetTester tester) async {
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final (width, pixels) = (await tester.binding.runAsync(() async {
    final image = await layer.toImage(
      view.paintBounds,
      pixelRatio: 1 / tester.view.devicePixelRatio,
    );
    final bytes = await image.toByteData();
    final width = image.width;
    image.dispose();
    return (width, bytes!);
  }))!;
  final height = pixels.lengthInBytes ~/ 4 ~/ width;

  final problems = <String>[];
  for (final element in find.byType(RichText).hitTestable().evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final area = MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & paragraph.size,
    ).intersect(Offset.zero & Size(width.toDouble(), height.toDouble()));
    if (area.width < 1 || area.height < 1) continue;
    final background = _mainColor(pixels, width, area);
    paragraph.text.visitChildren((span) {
      final (text, style) = (span as TextSpan).text == null
          ? ('', null)
          : (span.text!, span.style ?? paragraph.text.style);
      final color = style?.color;
      if (text.trim().isEmpty || color == null || color.a < 0.6) return true;
      final size = style?.fontSize ?? 14;
      final bold = (style?.fontWeight ?? FontWeight.normal).value >= 700;
      // Icons are letters of their own font.
      final icon = style?.fontFamily == 'MaterialIcons';
      final large = size >= 24 || (bold && size >= 18.5);
      final needed = icon || large ? 3 : 4.5;
      final found = contrast(Color.alphaBlend(color, background), background);
      if (found < needed) {
        problems.add('"$text": ${found.toStringAsFixed(2)} on $background');
      }
      return true;
    });
  }
  return problems;
}

/// The most frequent color of [area].
Color _mainColor(ByteData pixels, int width, Rect area) {
  final counts = <int, int>{};
  for (var y = area.top.floor(); y < area.bottom.floor(); y++) {
    for (var x = area.left.floor(); x < area.right.floor(); x++) {
      final color = pixels.getUint32((y * width + x) * 4);
      counts[color] = (counts[color] ?? 0) + 1;
    }
  }
  final rgba = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  return Color(0xFF000000 | rgba >> 8);
}
