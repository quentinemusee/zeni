import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/zeni_tester.dart';

/// Making the app one's own.
void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('the language changes at once, and lasts', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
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
    await zeni.tap("Langue de l'appareil");
    await zeni.see('Settings');
  });

  testWidgets('the budget month starts on pay day', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Budget month starts on');
    await zeni.tap('Day 10');
    await zeni.see('Day 10');
    await zeni.back();

    // Since the 10th only.
    zeni.dontSee('€1,438 spent of €1,900');
    await zeni.see(RegExp(r'^€\d+ spent of €1,900$'));
    await zeni.openTab('Budget');
    await zeni.see(RegExp('Dec 10 – Jan 9'));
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
    await zeni.see('€1,438 spent of €1,900');
  });
}
