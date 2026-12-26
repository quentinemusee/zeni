import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/read_only.dart';

import '../../helpers/pump_app.dart';

void main() {
  /// Answers whether a change is refused, below [scope].
  Future<bool> tryToChange(
    WidgetTester tester, {
    required Widget Function(Widget child) scope,
  }) async {
    late bool refused;
    await tester.pumpApp(
      scope(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => refused = ReadOnly.refuses(context),
            child: const Text('change'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('change'));
    await tester.pumpAndSettle();
    return refused;
  }

  testWidgets('lets changes start when connected', (tester) async {
    expect(await tryToChange(tester, scope: (child) => child), isFalse);
    expect(
      await tryToChange(
        tester,
        scope: (child) => ReadOnly(active: false, onRetry: () {}, child: child),
      ),
      isFalse,
    );
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('refuses them otherwise, and says why', (tester) async {
    var retries = 0;
    Widget scope(Widget child) =>
        ReadOnly(active: true, onRetry: () => retries++, child: child);

    expect(await tryToChange(tester, scope: scope), isTrue);
    expect(find.text('No connection'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(retries, 0);

    await tryToChange(tester, scope: scope);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(retries, 1);
  });
}
