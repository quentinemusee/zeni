import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/external_links.dart';

import '../support/demo_household.dart';
import '../support/zeni_tester.dart';

/// Making the app one's own.
void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('the name changes everywhere, also for the others', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('camille@example.org');
    await zeni.tap('Camille Moreau');
    // Nothing to save yet.
    await zeni.type('Shown to the members of your spaces', ' ');
    await zeni.tap('Save');
    await zeni.see('Your name');
    await zeni.type('Shown to the members of your spaces', 'Cam Moreau');
    await zeni.tap('Save');
    await zeni.see('Cam Moreau');
    expect(zeni.server.data.profiles.single['display_name'], 'Cam Moreau');
    await zeni.back();
    await zeni.see('Hello Cam');
  });

  testWidgets('the language changes at once, and lasts', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Device language');
    await zeni.tap('Language');
    await zeni.tap('Français');
    await zeni.see('Paramètres');
    await zeni.back();
    await zeni.see('Bonjour Camille');
    await zeni.openTab('Opérations');
    await zeni.see('Décembre');
    expect(zeni.server.data.profiles.first['locale'], 'fr');

    // The phone is in English: back to it.
    await zeni.openTab('Accueil');
    await zeni.tapIcon('Profil et paramètres');
    await zeni.tap('Langue');
    await zeni.tap("Langue de l'appareil");
    await zeni.see('Settings');
  });

  testWidgets('the categories open from the settings', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Categories');
    await zeni.see('New category');
    await zeni.back();
    await zeni.see('Settings');
  });

  testWidgets('the budget month starts on pay day', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Day 1');
    await zeni.tap('Budget month starts on');
    await zeni.tap('10');
    await zeni.see('Day 10');
    await zeni.back();

    // Since the 10th only.
    zeni.dontSee('€1,438.40 spent of €1,900');
    await zeni.see(RegExp(r'^€[\d,.]+ spent of €1,900$'));
    await zeni.openTab('Budget');
    await zeni.see(RegExp('Dec 10 – Jan 9'));
  });

  testWidgets('a group has its own month, set on its page', (tester) async {
    final zeni = await ZeniTester.start(tester);
    int startOf(String space) =>
        zeni.server.data.spaces.firstWhere(
              (row) => row['id'] == space,
            )['budget_month_start_day']!
            as int;

    // The settings are the user's own, whichever space shows.
    await zeni.tap('Maison');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Budget month starts on');
    await zeni.tap('28');
    await zeni.see('Day 28');
    expect(startOf(DemoHousehold.meSpace), 28);
    expect(startOf(DemoHousehold.homeSpace), 1);
    await zeni.back();

    await zeni.tap('Shared space');
    await zeni.tap('Budget month starts on');
    await zeni.tap('5');
    await zeni.see('Day 5');
    expect(startOf(DemoHousehold.meSpace), 28);
    expect(startOf(DemoHousehold.homeSpace), 5);
    await zeni.back();
    await zeni.openTab('Budget');
    await zeni.see(RegExp('Dec 5 – Jan 4'));

    // The figures of the other space followed too.
    await zeni.openTab('Home');
    await zeni.tap('Personal');
    await zeni.openTab('Budget');
    await zeni.see(RegExp('Nov 28 – Dec 27'));
  });

  testWidgets('says what it does with the data, and its version', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Privacy policy');
    await zeni.tap('Terms of use');
    expect(zeni.links.opened, [
      (url: Uri.parse('https://zeni-83bc3.web.app/privacy'), inBrowser: true),
      (url: Uri.parse('https://zeni-83bc3.web.app/terms'), inBrowser: true),
    ]);
    zeni.links.opening = const LinkNotOpened();
    await zeni.tap('Terms of use');
    await zeni.see("This page couldn't be opened.");
    await zeni.wait(const Duration(seconds: 5));
    await zeni.see('Zeni 1.2.0 (42)');
    await zeni.tap('Open source licenses');
    await zeni.see('1.2.0 (42)');
  });

  testWidgets('hidden amounts leave no figure behind', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Hide the amounts');
    for (final tab in ['Home', 'Accounts', 'Transactions', 'Budget']) {
      await zeni.openTab(tab);
      await zeni.see(RegExp('••••'));
      final figures = [
        for (final element in find.byType(RichText).evaluate())
          (element.widget as RichText).text.toPlainText(),
      ].where((text) => RegExp(r'€\d').hasMatch(text));
      expect(figures, isEmpty, reason: 'on the tab $tab');
    }
    // What another member suggests is no exception.
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.see('Budget Home maintenance: ••••');
    await zeni.tap('Personal');
    // Nothing either for who listens to the screen.
    final semantics = tester.ensureSemantics();
    await zeni.settle();
    expect(find.bySemanticsLabel(RegExp(r'€\d')), findsNothing);
    semantics.dispose();

    await zeni.tapIcon('Show the amounts');
    await zeni.see('€1,438.40 spent of €1,900');
  });
}
