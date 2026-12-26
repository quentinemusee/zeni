import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/theme/app_theme.dart';
import 'package:zeni/core/ui/action_tile.dart';

void main() {
  Future<void> pumpTile(WidgetTester tester, {double textScale = 1}) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: ActionTile(
              title: const Text('The link expires in 5 days'),
              trailing: TextButton(
                onPressed: () {},
                child: const Text('Reconnect'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the action is beside the text', (tester) async {
    await pumpTile(tester);
    final text = tester.getRect(find.text('The link expires in 5 days'));
    final action = tester.getRect(find.text('Reconnect'));
    expect(action.left, greaterThan(text.right));
  });

  testWidgets('large letters send it under the text', (tester) async {
    await pumpTile(tester, textScale: 1.5);
    final text = tester.getRect(find.text('The link expires in 5 days'));
    final action = tester.getRect(find.text('Reconnect'));
    expect(action.top, greaterThan(text.bottom));
    expect(action.right, greaterThan(300));
  });
}
