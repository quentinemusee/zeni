import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// Material 3 themes of Zeni: jade ink on washi paper.
///
/// Everything visual starts here and in [ZeniColors]: a new look changes
/// these two files, not the screens.
abstract final class AppTheme {
  /// The accent color.
  static const brandColor = Color(0xFF0F7F63);

  /// The radius of cards and sheets.
  static const radius = 24.0;

  /// The light theme.
  static ThemeData get light => _build(
    ColorScheme.fromSeed(seedColor: brandColor).copyWith(
      // Darker than the brand's stroke: it also writes texts.
      primary: const Color(0xFF0C7057),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFD5EBE1),
      onPrimaryContainer: const Color(0xFF07382B),
      secondaryContainer: const Color(0xFFE3EAE2),
      onSecondaryContainer: const Color(0xFF1F2A25),
      tertiary: const Color(0xFF4456A8),
      tertiaryContainer: const Color(0xFFE0E5F7),
      onTertiaryContainer: const Color(0xFF1A2657),
      error: const Color(0xFFB3322A),
      errorContainer: const Color(0xFFF9DFDA),
      onErrorContainer: const Color(0xFF5B130D),
      surface: const Color(0xFFFAF8F2),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFFFFEFB),
      surfaceContainer: const Color(0xFFF4F1E8),
      surfaceContainerHigh: const Color(0xFFEFEBE0),
      surfaceContainerHighest: const Color(0xFFE9E4D8),
      onSurface: const Color(0xFF1C211F),
      onSurfaceVariant: const Color(0xFF57605B),
      outline: const Color(0xFF7D857F),
      outlineVariant: const Color(0xFFDDD8CB),
    ),
    ZeniColors.light,
  );

  /// The dark theme.
  static ThemeData get dark => _build(
    ColorScheme.fromSeed(
      seedColor: brandColor,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF7FD1B5),
      onPrimary: const Color(0xFF00382B),
      primaryContainer: const Color(0xFF1C4A3D),
      onPrimaryContainer: const Color(0xFFC2EEDD),
      secondaryContainer: const Color(0xFF2A3430),
      onSecondaryContainer: const Color(0xFFDCE6E0),
      tertiary: const Color(0xFFB3C1F5),
      tertiaryContainer: const Color(0xFF2B3768),
      onTertiaryContainer: const Color(0xFFDDE3FB),
      error: const Color(0xFFFFB4A8),
      errorContainer: const Color(0xFF6B211A),
      onErrorContainer: const Color(0xFFFFDAD4),
      surface: const Color(0xFF111513),
      surfaceContainerLowest: const Color(0xFF0C0F0E),
      surfaceContainerLow: const Color(0xFF1B211F),
      surfaceContainer: const Color(0xFF1F2623),
      surfaceContainerHigh: const Color(0xFF29312E),
      surfaceContainerHighest: const Color(0xFF343D39),
      onSurface: const Color(0xFFECEAE3),
      onSurfaceVariant: const Color(0xFFB4BDB7),
      outline: const Color(0xFF8A938D),
      outlineVariant: const Color(0xFF38413D),
    ),
    ZeniColors.dark,
  );

  static ThemeData _build(ColorScheme scheme, ZeniColors colors) {
    final base = ThemeData(colorScheme: scheme);
    // The sizes and the line heights only join the colors in `Theme.of`: the
    // styles given to the components need them now.
    final sized = base.typography.englishLike.merge(base.textTheme);
    final text = sized.copyWith(
      displaySmall: sized.displaySmall?.copyWith(
        fontWeight: FontWeight.w500,
        letterSpacing: -0.5,
      ),
      headlineMedium: sized.headlineMedium?.copyWith(
        fontWeight: FontWeight.w500,
        letterSpacing: -0.25,
      ),
      headlineSmall: sized.headlineSmall?.copyWith(fontWeight: FontWeight.w500),
      titleLarge: sized.titleLarge?.copyWith(fontWeight: FontWeight.w500),
      titleMedium: sized.titleMedium?.copyWith(letterSpacing: 0),
      bodyLarge: sized.bodyLarge?.copyWith(letterSpacing: 0.1),
      bodyMedium: sized.bodyMedium?.copyWith(letterSpacing: 0.1),
      bodySmall: sized.bodySmall?.copyWith(letterSpacing: 0.1),
    );
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return base.copyWith(
      extensions: [colors],
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
        side: BorderSide(color: scheme.outlineVariant),
        shape: const StadiumBorder(),
        showCheckmark: false,
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainer,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: rounded,
        titleTextStyle: text.bodyLarge?.copyWith(color: scheme.onSurface),
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        height: 72,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
