import 'package:material_ui/material_ui.dart';

/// The colors of Zeni's identity: jade ink on washi paper, with vermilion
/// and amber kept for what needs attention.
///
/// The chart colors were checked for color blindness and contrast on their
/// surface, in both modes; change them together, never by eye.
@immutable
final class ZeniColors extends ThemeExtension<ZeniColors> {
  const new({
    required this.jade,
    required this.indigo,
    required this.amber,
    required this.vermilion,
    required this.income,
    required this.track,
    required this.ink,
    required this.shadow,
  });

  /// The tokens for light surfaces.
  static const light = ZeniColors(
    jade: Color(0xFF0F7F63),
    indigo: Color(0xFF5468C0),
    amber: Color(0xFFB08200),
    vermilion: Color(0xFFC23A2E),
    income: Color(0xFF0B6B53),
    track: Color(0xFFE6E1D5),
    ink: Color(0xFF1C211F),
    shadow: Color(0x141C211F),
  );

  /// The tokens for dark surfaces.
  static const dark = ZeniColors(
    jade: Color(0xFF3FA98A),
    indigo: Color(0xFF7C93E6),
    amber: Color(0xFFBE9220),
    vermilion: Color(0xFFD9544F),
    income: Color(0xFF7FD6BA),
    track: Color(0xFF333B38),
    ink: Color(0xFFECEAE3),
    shadow: Color(0x00000000),
  );

  /// Spending within its pace, and current accounts.
  final Color jade;

  /// Savings.
  final Color indigo;

  /// Spending ahead of its pace, and investments.
  final Color amber;

  /// Spending over its limit.
  final Color vermilion;

  /// The text of money coming in.
  final Color income;

  /// The empty part of rings and bars.
  final Color track;

  /// Marks drawn on a surface, such as the notch of today.
  final Color ink;

  /// The soft shadow under cards.
  final Color shadow;

  @override
  ZeniColors copyWith({
    Color? jade,
    Color? indigo,
    Color? amber,
    Color? vermilion,
    Color? income,
    Color? track,
    Color? ink,
    Color? shadow,
  }) => ZeniColors(
    jade: jade ?? this.jade,
    indigo: indigo ?? this.indigo,
    amber: amber ?? this.amber,
    vermilion: vermilion ?? this.vermilion,
    income: income ?? this.income,
    track: track ?? this.track,
    ink: ink ?? this.ink,
    shadow: shadow ?? this.shadow,
  );

  @override
  ZeniColors lerp(ZeniColors? other, double t) => other == null
      ? this
      : ZeniColors(
          jade: Color.lerp(jade, other.jade, t)!,
          indigo: Color.lerp(indigo, other.indigo, t)!,
          amber: Color.lerp(amber, other.amber, t)!,
          vermilion: Color.lerp(vermilion, other.vermilion, t)!,
          income: Color.lerp(income, other.income, t)!,
          track: Color.lerp(track, other.track, t)!,
          ink: Color.lerp(ink, other.ink, t)!,
          shadow: Color.lerp(shadow, other.shadow, t)!,
        );
}

/// Shortcut to the identity colors.
extension ZeniColorsContext on BuildContext {
  /// The colors of the current theme.
  ZeniColors get zeniColors =>
      Theme.of(this).extension<ZeniColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? ZeniColors.dark
          : ZeniColors.light);
}
