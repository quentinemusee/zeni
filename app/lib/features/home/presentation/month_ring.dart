import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/brush_ring.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// The month as one brush stroke around the day: the stroke is what is
/// spent, the knob is where the month stands. Turning the knob travels
/// through the month, day by day.
class MonthRing extends StatefulWidget {
  /// Creates the ring of [days] days, on the one at [index].
  const new({
    required this.days,
    required this.today,
    required this.index,
    required this.dayOfMonth,
    required this.shareOf,
    required this.color,
    required this.onChanged,
    required this.semanticLabel,
    required this.semanticValueOf,
    required this.child,
    super.key,
  });

  /// How many days the month has.
  final int days;

  /// The place of today among them.
  final int today;

  /// The place of the day looked at.
  final int index;

  /// The number shown on the knob for the day at an index.
  final String Function(int index) dayOfMonth;

  /// The share of the month's money spent at the end of the day at an
  /// index; above 1 when it is exceeded.
  final double Function(int index) shareOf;

  /// The color of the stroke, which must be explained by a text nearby.
  final Color color;

  /// Looks at another day.
  final ValueChanged<int> onChanged;

  /// What the ring is, for screen readers.
  final String semanticLabel;

  /// What it tells of the day at an index, for screen readers.
  final String Function(int index) semanticValueOf;

  /// What is written inside.
  final Widget child;

  @override
  State<MonthRing> createState() => _MonthRingState();
}

class _MonthRingState extends State<MonthRing> {
  bool _turning = false;

  static const _knob = 48.0;

  /// The place of the day at [index] on the ring, 0 and 1 being the top.
  double _elapsed(int index) => (index + 1) / widget.days;

  /// The day at [position] in a ring of [size]; the ends of the month touch
  /// each other at the top, without a way from one to the other.
  int _indexAt(Offset position, double size) {
    final offset = position - Offset(size / 2, size / 2);
    final share = (atan2(offset.dy, offset.dx) / (2 * pi) + 0.25) % 1.0;
    final days = widget.days;
    final index = (share * days).round() - 1;
    final from = widget.index;
    if (index < 0) return from > days / 2 ? days - 1 : 0;
    if (from > days * 0.75 && index < days * 0.25) return days - 1;
    if (from < days * 0.25 && index > days * 0.75) return 0;
    return index;
  }

  void _show(int index) {
    if (index == widget.index || index < 0 || index >= widget.days) return;
    unawaited(HapticFeedback.selectionClick());
    widget.onChanged(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.zeniColors;
    final theme = Theme.of(context);
    final index = widget.index;
    final still = MediaQuery.disableAnimationsOf(context);
    final past = index < widget.today;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = min(constraints.maxWidth, 304).toDouble();
        final radius = size / 2 - _knob / 2;
        final angle = 2 * pi * _elapsed(index) - pi / 2;
        final knob =
            Offset(size / 2, size / 2) +
            Offset(cos(angle), sin(angle)) * radius;
        return Center(
          child: Semantics(
            // What stands in the middle speaks for itself.
            container: true,
            explicitChildNodes: true,
            slider: true,
            label: widget.semanticLabel,
            value: widget.semanticValueOf(index),
            increasedValue: index + 1 < widget.days
                ? widget.semanticValueOf(index + 1)
                : null,
            decreasedValue: index > 0
                ? widget.semanticValueOf(index - 1)
                : null,
            onIncrease: index + 1 < widget.days ? () => _show(index + 1) : null,
            onDecrease: index > 0 ? () => _show(index - 1) : null,
            child: SizedBox.square(
              dimension: size,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      // The stroke is drawn once, as with a brush.
                      tween: Tween(begin: still ? 1 : 0, end: 1),
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (context, drawn, _) => CustomPaint(
                        painter: _RingPainter(
                          radius: radius,
                          spent:
                              widget.shareOf(min(index, widget.today)) * drawn,
                          ghost: past
                              ? widget.shareOf(widget.today) * drawn
                              : null,
                          expected: index > widget.today
                              ? widget.shareOf(index) * drawn
                              : null,
                          todayAt: index == widget.today
                              ? null
                              : _elapsed(widget.today),
                          color: widget.color,
                          track: colors.track,
                          ink: colors.ink,
                          surface: theme.colorScheme.surface,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      excludeFromSemantics: true,
                      onTapUp: (details) {
                        final from =
                            details.localPosition - Offset(size / 2, size / 2);
                        if ((from.distance - radius).abs() < _knob / 2) {
                          _show(_indexAt(details.localPosition, size));
                        }
                      },
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      // The square that fits inside the stroke.
                      padding: EdgeInsets.all(size / 2 - (radius - 20) * 0.78),
                      child: Center(child: widget.child),
                    ),
                  ),
                  Positioned(
                    left: knob.dx - _knob / 2,
                    top: knob.dy - _knob / 2,
                    child: _Knob(
                      size: _knob,
                      label: widget.dayOfMonth(index),
                      turning: _turning,
                      onTurning: (turning) =>
                          setState(() => _turning = turning),
                      onMoved: (global) {
                        final box = context.findRenderObject()! as RenderBox;
                        final origin = box.localToGlobal(
                          Offset((box.size.width - size) / 2, 0),
                        );
                        _show(_indexAt(global - origin, size));
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The day looked at. Only the knob takes the finger: the page still
/// scrolls from anywhere else on the ring.
class _Knob extends StatelessWidget {
  const new({
    required this.size,
    required this.label,
    required this.turning,
    required this.onTurning,
    required this.onMoved,
  });

  final double size;
  final String label;
  final bool turning;
  final ValueChanged<bool> onTurning;
  final ValueChanged<Offset> onMoved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.zeniColors;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        _EagerPanRecognizer:
            GestureRecognizerFactoryWithHandlers<_EagerPanRecognizer>(
              _EagerPanRecognizer.new,
              (recognizer) => recognizer
                ..onStart = ((_) => onTurning(true))
                ..onUpdate = ((details) => onMoved(details.globalPosition))
                ..onEnd = ((_) => onTurning(false))
                ..onCancel = (() => onTurning(false)),
            ),
      },
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: AnimatedScale(
            scale: turning ? 1.2 : 1,
            duration: const Duration(milliseconds: 120),
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.ink,
                border: Border.all(
                  color: theme.colorScheme.surface,
                  width: 3,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: ExcludeSemantics(
                child: Text(
                  label,
                  textScaler: TextScaler.noScaling,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.surface,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Takes the finger at once, before the page scrolls.
class _EagerPanRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _RingPainter extends CustomPainter {
  const new({
    required this.radius,
    required this.spent,
    required this.ghost,
    required this.expected,
    required this.todayAt,
    required this.color,
    required this.track,
    required this.ink,
    required this.surface,
  });

  final double radius;
  final double spent;
  final double? ghost;
  final double? expected;
  final double? todayAt;
  final Color color;
  final Color track;
  final Color ink;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = track,
    );
    if (ghost case final ghost?) {
      _stroke(canvas, center, ghost, color.withValues(alpha: 0.28));
    }
    if (expected case final expected?) {
      _stroke(canvas, center, expected, color.withValues(alpha: 0.38));
    }
    _stroke(canvas, center, spent, color);
    if (todayAt case final todayAt?) {
      final angle = 2 * pi * todayAt - pi / 2;
      final direction = Offset(cos(angle), sin(angle));
      canvas.drawLine(
        center + direction * (radius - 15),
        center + direction * (radius + 15),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = ink,
      );
    }
  }

  void _stroke(Canvas canvas, Offset center, double share, Color color) =>
      paintBrushStroke(
        canvas,
        center,
        radius: radius,
        share: share,
        color: color,
        surface: surface,
      );

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      spent != oldDelegate.spent ||
      ghost != oldDelegate.ghost ||
      expected != oldDelegate.expected ||
      todayAt != oldDelegate.todayAt ||
      color != oldDelegate.color ||
      track != oldDelegate.track ||
      ink != oldDelegate.ink ||
      surface != oldDelegate.surface;
}
