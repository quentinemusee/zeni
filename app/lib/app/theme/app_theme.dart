import 'package:material_ui/material_ui.dart';

/// Material 3 themes built from Zeni's (provisional) brand color.
abstract final class AppTheme {
  /// Provisional jade accent; to be replaced once the mock-ups exist.
  static const brandColor = Color(0xFF2F7D6D);

  /// The light theme.
  static ThemeData get light => _build(Brightness.light);

  /// The dark theme.
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: brandColor,
      brightness: brightness,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    ),
  );
}
