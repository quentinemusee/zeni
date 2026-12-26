import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// A balance day after day; sliding a finger along it reads any day.
class BalanceCurve extends StatefulWidget {
  /// Creates a curve through [cents], oldest first (two days at least).
  const new({
    required this.cents,
    required this.onRead,
    required this.semanticLabel,
    this.height = 112,
    super.key,
  });

  /// The balance of each day.
  final List<int> cents;

  /// Tells which day is read, or `null` when the finger leaves.
  final ValueChanged<int?> onRead;

  /// What the curve tells, for screen readers.
  final String semanticLabel;

  /// Its height.
  final double height;

  @override
  State<BalanceCurve> createState() => _BalanceCurveState();
}

class _BalanceCurveState extends State<BalanceCurve> {
  int? _index;

  void _read(double x, double width) {
    final count = widget.cents.length;
    final index = (x / width * (count - 1)).round().clamp(0, count - 1);
    if (index == _index) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _index = index);
    widget.onRead(index);
  }

  void _leave() {
    setState(() => _index = null);
    widget.onRead(null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.zeniColors;
    return Semantics(
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _read(d.localPosition.dx, width),
            onHorizontalDragUpdate: (d) => _read(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) => _leave(),
            onHorizontalDragCancel: _leave,
            child: CustomPaint(
              size: Size(width, widget.height),
              painter: _CurvePainter(
                cents: widget.cents,
                index: _index,
                line: colors.jade,
                ink: colors.ink,
                grid: Theme.of(context).colorScheme.outlineVariant,
                surface: Theme.of(context).colorScheme.surface,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  new({
    required this.cents,
    required this.index,
    required this.line,
    required this.ink,
    required this.grid,
    required this.surface,
  });

  final List<int> cents;
  final int? index;
  final Color line;
  final Color ink;
  final Color grid;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 8.0;
    final lowest = cents.reduce(min);
    final highest = cents.reduce(max);
    final span = highest == lowest ? 1 : highest - lowest;
    final height = size.height - 2 * inset;
    final width = size.width - 2 * inset;
    double y(int value) => highest == lowest
        ? size.height / 2
        : inset + height * (1 - (value - lowest) / span);
    double x(int day) => inset + width * day / (cents.length - 1);

    // Steps: a balance changes at once, it never slopes between two days.
    final path = Path()..moveTo(x(0), y(cents.first));
    for (var day = 1; day < cents.length; day++) {
      final middle = (x(day - 1) + x(day)) / 2;
      path.cubicTo(
        middle,
        y(cents[day - 1]),
        middle,
        y(cents[day]),
        x(day),
        y(cents[day]),
      );
    }
    final wash = Path.from(path)
      ..lineTo(x(cents.length - 1), size.height)
      ..lineTo(x(0), size.height)
      ..close();
    canvas.drawPath(
      wash,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.16), line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    if (lowest < 0 && highest > 0) {
      canvas.drawLine(
        Offset(0, y(0)),
        Offset(size.width, y(0)),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final day = index ?? cents.length - 1;
    final point = Offset(x(day), y(cents[day]));
    if (index != null) {
      canvas.drawLine(
        Offset(point.dx, 0),
        Offset(point.dx, size.height),
        Paint()
          ..color = ink.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
    }
    canvas
      ..drawCircle(point, 7, Paint()..color = surface)
      ..drawCircle(point, 5, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.cents != cents ||
      old.index != index ||
      old.line != line ||
      old.ink != ink ||
      old.surface != surface;
}
