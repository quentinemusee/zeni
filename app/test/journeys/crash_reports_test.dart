import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/zeni_tester.dart';

/// Telling whoever makes Zeni what goes wrong in it, for those who agree.
void main() {
  setUpAll(loadPhoneFonts);

  const question = 'Zeni ran into a problem';

  Future<ZeniTester> afterCrash(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni
      ..dontSee(question)
      ..crashReports.crash();
    await zeni.relaunch();
    await zeni.see(question);
    expect(zeni.crashReports.sent, 0);
    return zeni;
  }

  bool isOn(WidgetTester tester) => tester
      .widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Send crash reports'),
      )
      .value;

  testWidgets('a report leaves once the user agreed, like the next ones', (
    tester,
  ) async {
    final zeni = await afterCrash(tester);
    await zeni.tap('Send');
    await zeni.see('Thank you. You can change your mind in the settings.');
    zeni.dontSee(question);
    expect(zeni.crashReports.sent, 1);

    zeni.crashReports.crash();
    await zeni.relaunch();
    await zeni.see('To do');
    zeni.dontSee(question);
    expect(zeni.crashReports.sent, 2);
  });

  testWidgets('who refuses is not asked again', (tester) async {
    final zeni = await afterCrash(tester);
    await zeni.tapIcon('No thanks');
    zeni.dontSee(question);
    expect(zeni.crashReports.waiting, 0);

    zeni.crashReports.crash();
    await zeni.relaunch();
    await zeni.see('To do');
    zeni.dontSee(question);
    expect(zeni.crashReports.sent, 0);
  });

  testWidgets('the settings change it at any time', (tester) async {
    final zeni = await afterCrash(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Send crash reports');
    expect(isOn(tester), isFalse);
    await zeni.tap('Send crash reports');
    expect(isOn(tester), isTrue);
    expect(zeni.crashReports.sent, 1);
    await zeni.back();
    zeni.dontSee(question);

    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Send crash reports');
    expect(isOn(tester), isFalse);
    zeni.crashReports.crash();
    expect(zeni.crashReports.sent, 1);
  });

  testWidgets('nothing is asked where nobody can receive a report', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.crashReports
      ..isAvailable = false
      ..crash();
    await zeni.relaunch();
    zeni.dontSee(question);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Terms of use');
    await zeni.see('Open source licenses');
    zeni.dontSee('Send crash reports');
  });
}
