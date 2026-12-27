import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/theme/app_theme.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';

import '../../support/contrast.dart';

void main() {
  for (final theme in [AppTheme.light, AppTheme.dark]) {
    testWidgets('icons show in every color (${theme.brightness.name})', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Column(
            children: [
              for (final color in [null, ...categoryColors])
                CategoryAvatar(
                  category: Category(id: '', spaceId: '', color: color),
                ),
            ],
          ),
        ),
      );
      final avatars = tester.widgetList<CircleAvatar>(
        find.byType(CircleAvatar),
      );
      expect(avatars, hasLength(categoryColors.length + 1));
      for (final avatar in avatars) {
        final (icon, back) = (avatar.foregroundColor!, avatar.backgroundColor!);
        expect(contrast(icon, back), greaterThan(3), reason: '$icon on $back');
      }
    });
  }
}
