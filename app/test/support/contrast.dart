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
    // Icons are letters of their own font.
    final isIcon = _familyOf(paragraph.text) == 'MaterialIcons';
    final background = _mainColor(pixels, width, area, edges: isIcon);
    paragraph.text.visitChildren((span) {
      final (text, style) = (span as TextSpan).text == null
          ? ('', null)
          : (span.text!, span.style ?? paragraph.text.style);
      final color = style?.color;
      if (text.trim().isEmpty || color == null || color.a < 0.6) return true;
      final size = style?.fontSize ?? 14;
      final bold = (style?.fontWeight ?? FontWeight.normal).value >= 700;
      final large = size >= 24 || (bold && size >= 18.5);
      final needed = isIcon || large ? 3 : 4.5;
      final found = contrast(Color.alphaBlend(color, background), background);
      if (found < needed) {
        problems.add('"$text": ${found.toStringAsFixed(2)} on $background');
      }
      return true;
    });
  }
  return problems;
}

String? _familyOf(InlineSpan text) =>
    text is TextSpan ? text.style?.fontFamily : null;

/// The most frequent color of [area], or of its [edges] alone: a full icon
/// hides more of its background than it shows.
Color _mainColor(ByteData pixels, int width, Rect area, {required bool edges}) {
  final counts = <int, int>{};
  final (top, bottom) = (area.top.floor(), area.bottom.floor());
  final (left, right) = (area.left.floor(), area.right.floor());
  for (var y = top; y < bottom; y++) {
    final inside = edges && y > top && y < bottom - 1;
    for (var x = left; x < right; x += inside ? max(1, right - left - 1) : 1) {
      final color = pixels.getUint32((y * width + x) * 4);
      counts[color] = (counts[color] ?? 0) + 1;
    }
  }
  final rgba = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  return Color(0xFF000000 | rgba >> 8);
}
