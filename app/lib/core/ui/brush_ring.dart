import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// Paints the sign of Zeni around [center]: a brush stroke that starts at
/// the top and covers [share] of the circle, full where it starts, drier
/// where it stops, as the ensō circles of Zen calligraphy.
///
/// The hairs of the brush part at the end of a long stroke and let the
/// [surface] through.
void paintBrushStroke(
  Canvas canvas,
  Offset center, {
  required double radius,
  required double share,
  required Color color,
  required Color surface,
  double width = 22,
}) {
  if (share <= 0) return;
  final sweep = 2 * pi * min(share, 1);
  // One step every two degrees keeps the edges smooth.
  final steps = max(2, (sweep / (pi / 90)).ceil());
  final outer = <Offset>[];
  final inner = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final along = sweep * i / steps;
    final angle = along - pi / 2;
    final grain = 1 + 0.035 * sin(along * 3.1 + 0.6) + 0.02 * sin(along * 7.3);
    // Thinner as the ink runs out, over the whole circle.
    final half = width * (1 - 0.32 * along / (2 * pi)) * grain / 2;
    final direction = Offset(cos(angle), sin(angle));
    outer.add(center + direction * (radius + half));
    inner.add(center + direction * (radius - half));
  }
  final startWidth = (outer.first - inner.first).distance;
  final endWidth = (outer.last - inner.last).distance;
  final path = Path()..moveTo(outer.first.dx, outer.first.dy);
  for (final point in outer.skip(1)) {
    path.lineTo(point.dx, point.dy);
  }
  path.arcToPoint(inner.last, radius: Radius.circular(endWidth / 2));
  for (final point in inner.reversed.skip(1)) {
    path.lineTo(point.dx, point.dy);
  }
  path
    ..arcToPoint(outer.first, radius: Radius.circular(startWidth / 2))
    ..close();
  canvas.drawPath(path, Paint()..color = color);

  if (sweep < pi / 3) return;
  for (final (offset, length, alpha) in [
    (-0.22, 0.34, 0.5),
    (0.16, 0.24, 0.6),
  ]) {
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius + offset * endWidth),
      sweep - length - pi / 2,
      length - 0.05,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.4
        ..color = surface.withValues(alpha: alpha),
    );
  }
}

/// The sign of Zeni around [child], drawn once as with a brush.
class BrushRing extends StatelessWidget {
  /// Creates the ring.
  const new({required this.size, required this.child, super.key});

  /// Its width and height.
  final double size;

  /// What stands in the middle.
  final Widget child;

  /// How much of the circle the stroke covers.
  static const share = 0.84;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final color = context.zeniColors.jade;
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: still ? Duration.zero : const Duration(milliseconds: 1100),
        curve: Curves.easeInOutCubic,
        builder: (context, drawn, child) => CustomPaint(
          painter: _BrushPainter(
            share: share * drawn,
            color: color,
            surface: surface,
          ),
          child: child,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _BrushPainter extends CustomPainter {
  const new({required this.share, required this.color, required this.surface});

  final double share;
  final Color color;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.shortestSide * 0.09;
    paintBrushStroke(
      canvas,
      size.center(Offset.zero),
      radius: (size.shortestSide - width * 1.1) / 2,
      share: share,
      color: color,
      surface: surface,
      width: width,
    );
  }

  @override
  bool shouldRepaint(_BrushPainter oldDelegate) =>
      share != oldDelegate.share ||
      color != oldDelegate.color ||
      surface != oldDelegate.surface;
}
