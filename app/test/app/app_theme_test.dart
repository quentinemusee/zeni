import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/app/theme/app_theme.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

import '../support/contrast.dart';

void main() {
  for (final theme in [AppTheme.light, AppTheme.dark]) {
    final scheme = theme.colorScheme;
    final colors = theme.extension<ZeniColors>()!;
    final surfaces = {
      'surface': scheme.surface,
      'cards': scheme.surfaceContainerLow,
      'containers': scheme.surfaceContainer,
    };

    group('the ${theme.brightness.name} theme', () {
      test('can be read', () {
        final pairs = {
          for (final MapEntry(key: name, value: surface) in surfaces.entries)
            for (final (text, color) in [
              ('texts', scheme.onSurface),
              ('secondary texts', scheme.onSurfaceVariant),
              ('links', scheme.primary),
              ('errors', scheme.error),
              ('income', colors.income),
            ])
              '$text on $name': (color, surface),
          'filled buttons': (scheme.onPrimary, scheme.primary),
          'selected chips': (scheme.onSurface, scheme.primaryContainer),
          'primary': (scheme.onPrimaryContainer, scheme.primaryContainer),
          'secondary': (scheme.onSecondaryContainer, scheme.secondaryContainer),
          'tertiary': (scheme.onTertiaryContainer, scheme.tertiaryContainer),
          'error': (scheme.onErrorContainer, scheme.errorContainer),
        };
        for (final MapEntry(key: name, value: (text, back)) in pairs.entries) {
          expect(contrast(text, back), greaterThan(4.5), reason: name);
        }
      });

      test('gives the texts of the components a size and a line height', () {
        for (final (name, style) in [
          ('page titles', theme.appBarTheme.titleTextStyle),
          ('list titles', theme.listTileTheme.titleTextStyle),
          ('list subtitles', theme.listTileTheme.subtitleTextStyle),
          ('chips', theme.chipTheme.labelStyle),
        ]) {
          expect(style?.fontSize, isNotNull, reason: name);
          expect(style?.height, isNotNull, reason: name);
        }
      });

      test('draws strokes that show', () {
        for (final MapEntry(key: name, value: surface) in surfaces.entries) {
          for (final stroke in [
            colors.jade,
            colors.indigo,
            colors.amber,
            colors.vermilion,
            colors.ink,
          ]) {
            expect(contrast(stroke, surface), greaterThan(3), reason: name);
          }
        }
      });
    });
  }
}
