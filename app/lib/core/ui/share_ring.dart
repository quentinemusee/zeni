import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// A ring cut in parts, each as long as its share of the whole and in its
/// own color, the first one starting at the top; [child] shows in the
/// middle.
class ShareRing extends StatelessWidget {
  /// Creates the ring of [parts].
  const new({
    required this.parts,
    this.child,
    this.size = 220,
    this.stroke = 26,
    super.key,
  });

  /// What each part weighs, in any unit, and its color.
  final List<(num weight, Color color)> parts;

  /// What shows in the middle.
  final Widget? child;

  /// The width and height of the ring.
  final double size;

  /// How thick the ring is.
  final double stroke;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _RingPainter(
        parts: parts,
        stroke: stroke,
        empty: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      child: Padding(
        padding: EdgeInsets.all(stroke + 12),
        child: Center(child: child),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const new({required this.parts, required this.stroke, required this.empty});

  final List<(num weight, Color color)> parts;
  final double stroke;
  final Color empty;

  /// The space between two parts, in radians.
  static const _gap = 0.03;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final all = parts.fold<num>(0, (sum, part) => sum + part.$1);
    if (all <= 0) {
      canvas.drawArc(rect, 0, 2 * pi, false, paint..color = empty);
      return;
    }
    final gap = parts.length > 1 ? _gap : 0.0;
    var start = -pi / 2;
    for (final (weight, color) in parts) {
      final sweep = 2 * pi * weight / all;
      // A part too thin for a gap still shows as a line.
      canvas.drawArc(
        rect,
        start + gap / 2,
        max(sweep - gap, 0.004),
        false,
        paint..color = color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.parts != parts || old.stroke != stroke || old.empty != empty;
}
