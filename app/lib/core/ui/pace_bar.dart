import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// Zeni's one visual idea: the stroke is what is spent, the notch is today.
///
/// A stroke past the notch means the money goes faster than the month.
class PaceBar extends StatelessWidget {
  /// Creates a bar filled to [share] (above 1 when exceeded).
  const new({
    required this.share,
    required this.color,
    this.pace,
    this.height = 8,
    this.semanticLabel,
    super.key,
  });

  /// The share spent.
  final double share;

  /// The share of the month elapsed, `null` without a notch.
  final double? pace;

  /// The color of the stroke, which must be explained by a text nearby.
  final Color color;

  /// The thickness of the bar.
  final double height;

  /// What the bar tells, for screen readers; it is decorative otherwise.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: semanticLabel,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share.clamp(0, 1)),
        duration: still ? Duration.zero : const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => CustomPaint(
          size: Size(double.infinity, height + 6),
          painter: _PacePainter(
            share: value,
            pace: pace,
            thickness: height,
            color: color,
            track: context.zeniColors.track,
            ink: context.zeniColors.ink,
            surface: Theme.of(context).colorScheme.surfaceContainerLow,
          ),
        ),
      ),
    );
  }
}

class _PacePainter extends CustomPainter {
  new({
    required this.share,
    required this.pace,
    required this.thickness,
    required this.color,
    required this.track,
    required this.ink,
    required this.surface,
  });

  final double share;
  final double? pace;
  final double thickness;
  final Color color;
  final Color track;
  final Color ink;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final top = (size.height - thickness) / 2;
    final radius = Radius.circular(thickness / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, thickness),
        radius,
      ),
      Paint()..color = track,
    );
    if (share > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          // A sliver still shows that something was spent.
          Rect.fromLTWH(0, top, max(thickness, size.width * share), thickness),
          radius,
        ),
        Paint()..color = color,
      );
    }
    if (pace case final pace?) {
      final x = (size.width * pace.clamp(0, 1)).clamp(1.5, size.width - 1.5);
      final notch = Rect.fromCenter(
        center: Offset(x, size.height / 2),
        width: 3,
        height: size.height,
      );
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(notch.inflate(1.5), const Radius.circular(3)),
          Paint()..color = surface,
        )
        ..drawRRect(
          RRect.fromRectAndRadius(notch, const Radius.circular(1.5)),
          Paint()..color = ink,
        );
    }
  }

  @override
  bool shouldRepaint(_PacePainter old) =>
      old.share != share ||
      old.pace != pace ||
      old.color != color ||
      old.track != track ||
      old.ink != ink ||
      old.surface != surface ||
      old.thickness != thickness;
}
