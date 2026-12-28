import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/device_auth.dart';

import '../support/bank_files.dart';
import '../support/demo_household.dart';
import '../support/reach.dart';
import '../support/zeni_tester.dart';

/// The app without touching the screen, with the keys of a keyboard. That they
/// reach whatever a finger taps is checked in `accessibility_test.dart`.
void main() {
  setUpAll(loadPhoneFonts);

  Future<void> press(ZeniTester zeni, LogicalKeyboardKey key) async {
    await zeni.tester.sendKeyEvent(key);
    await zeni.settle();
  }

  testWidgets('the keys work as soon as the app shows', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await press(zeni, LogicalKeyboardKey.tab);
    expect(keyboardFocusShows(), isTrue);
    await press(zeni, LogicalKeyboardKey.enter);
    await zeni.see('Settings');
    await press(zeni, LogicalKeyboardKey.tab);
    await press(zeni, LogicalKeyboardKey.enter);
    await zeni.see('Hello Camille');
  });

  testWidgets('they open the lock, then go on where they were', (tester) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'lidl');
    final field = FocusManager.instance.primaryFocus;

    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(minutes: 5));
    await zeni.see('Your accounts are locked');
    zeni.deviceAuth
      ..asked.clear()
      ..answer = DeviceAuthResult.granted;
    await press(zeni, LogicalKeyboardKey.tab);
    expect(keyboardFocusShows(), isTrue);
    await press(zeni, LogicalKeyboardKey.enter);
    expect(zeni.deviceAuth.asked, ['Unlock Zeni']);
    await zeni.see('Lidl Villeurbanne');
    expect(FocusManager.instance.primaryFocus, field);
  });

  testWidgets('they leave out a page that another one covers', (tester) async {
    final zeni = await ZeniTester.start(tester);
    // Under what the notification opens, a page that has never shown.
    await zeni.openLink('/dev/bank/return?error=access_denied&state=state-1');
    await zeni.tap('Back to accounts');
    zeni.pushes.tap('notification-2');
    await zeni.settle();
    await zeni.openTab('Budget');
    await zeni.back();
    for (final key in const [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.tab,
    ]) {
      await press(zeni, key);
      expect(keyboardFocusShows(), isTrue);
    }
  });

  testWidgets('they reach a page that opens along with the one it covers', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.open('n26.csv', bankFiles['N26']!);
    await zeni.settle();
    await zeni.tap('PEA');
    await zeni.see('4 new transactions');
    for (final key in const [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(zeni, key);
      expect(keyboardFocusShows(), isTrue);
    }
  });

  testWidgets('they move among choices without taking any', (tester) async {
    final zeni = await ZeniTester.start(tester);
    final account = zeni.server.data.accounts.firstWhere(
      (row) => row['id'] == DemoHousehold.online,
    );
    await zeni.openTab('Accounts');
    await zeni.tap('Compte en ligne');
    await zeni.tapIcon('Account options');
    await zeni.tap('Change type');
    expect(account['kind'], 'checking');
    await press(zeni, LogicalKeyboardKey.arrowDown);
    await press(zeni, LogicalKeyboardKey.arrowDown);
    await zeni.see('Change type');
    expect(account['kind'], 'checking');
    await press(zeni, LogicalKeyboardKey.enter);
    zeni.dontSee('Change type');
    expect(account['kind'], 'savings');
  });

  testWidgets('they bring back what a finger scrolled away', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.drag(find.byType(CustomScrollView), const Offset(0, -300));
    for (final key in const [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ]) {
      await press(zeni, key);
      expect(keyboardFocusShows(), isTrue, reason: key.debugName);
    }
  });
}
