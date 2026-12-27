import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/zeni_tester.dart';

/// Writes down what the app gives the widget of the home screen: the tests of
/// its Android side (`src/test/kotlin/.../widget`) draw it.
///
/// After a change of the content: `flutter test --update-goldens test/contract`.
void main() {
  testWidgets('the Android side is tested with what the app gives', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, locale: const Locale('fr'));
    zeni.homeWidget.place();
    await zeni.updateWidget();
    final content = const JsonEncoder.withIndent('  ')
        .convert(jsonDecode(zeni.homeWidget.content!));
    final file = File('android/app/src/test/resources/home_widget.json');
    if (autoUpdateGoldenFiles) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync('$content\n');
      return;
    }
    expect(
      file.readAsStringSync().replaceAll('\r\n', '\n'),
      '$content\n',
      reason:
          'What the widget shows changed. Run '
          'flutter test --update-goldens test/contract, then the Kotlin tests.',
    );
  });
}
