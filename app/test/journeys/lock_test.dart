import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/device_auth.dart';

import '../support/demo_household.dart';
import '../support/zeni_tester.dart';

/// The lock of the app: nobody but the owner of the phone sees the accounts.
void main() {
  setUpAll(loadPhoneFonts);

  const locked = 'Your accounts are locked';
  const month = '€1,438 spent of €1,900';

  testWidgets('the lock is turned on in the settings, then asks at launch', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    expect(zeni.deviceAuth.asked, isEmpty);
    await zeni.tapIcon('Profile and settings');
    // Someone else holds the phone.
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.tap('Lock the app');
    expect(zeni.deviceAuth.asked, ["Confirm it's you"]);
    await zeni.relaunch();
    await zeni.see(month);

    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Lock the app');
    await zeni.see('Settings');
    zeni.deviceAuth.asked.clear();
    await zeni.relaunch();
    expect(zeni.deviceAuth.asked, ['Unlock Zeni']);
    await zeni.see(month);

    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Lock the app');
    zeni.deviceAuth.asked.clear();
    await zeni.relaunch();
    expect(zeni.deviceAuth.asked, isEmpty);
    await zeni.see(month);
  });

  testWidgets('a phone without a screen lock cannot lock the app', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.deviceAuth.answer = DeviceAuthResult.unavailable;
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Lock the app');
    await zeni.see(RegExp('^First set up a screen lock'));
    await zeni.relaunch();
    await zeni.see(month);
  });

  testWidgets('nothing shows until the owner answers', (tester) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    await zeni.see(month);

    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.relaunch();
    await zeni.see(locked);
    zeni
      ..dontSee(month)
      ..dontSee('Home');
    // Nor can it be heard.
    final semantics = tester.ensureSemantics();
    await zeni.settle();
    expect(find.semantics.byLabel(RegExp('€|Camille')), findsNothing);
    semantics.dispose();

    await zeni.tap('Unlock');
    await zeni.see(locked);
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tap('Unlock');
    await zeni.see(month);
    zeni.dontSee(locked);
  });

  testWidgets('it asks again after five minutes away, on the same page', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'lidl');
    zeni.deviceAuth.asked.clear();
    await zeni.leaveFor(const Duration(minutes: 4));
    expect(zeni.deviceAuth.asked, isEmpty);
    await zeni.see('Lidl Villeurbanne');

    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(minutes: 5));
    expect(zeni.deviceAuth.asked, hasLength(1));
    await zeni.see(locked);
    zeni.dontSee('Lidl Villeurbanne');
    // The keyboard does not stay above the lock.
    expect(tester.testTextInput.isVisible, isFalse);

    // Back another time, the phone asks by itself.
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.leaveFor(const Duration(seconds: 10));
    expect(zeni.deviceAuth.asked, hasLength(2));
    await zeni.see('Lidl Villeurbanne');
  });

  testWidgets('a clock set back does not open it', (tester) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(days: -1));
    await zeni.see(locked);
  });

  testWidgets('a question taken away comes back, an answered one does not', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    // The screen goes off during the question.
    zeni.deviceAuth
      ..asked.clear()
      ..answer = DeviceAuthResult.interrupted;
    await zeni.leaveFor(const Duration(hours: 1));
    expect(zeni.deviceAuth.asked, hasLength(1));
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(minutes: 1));
    expect(zeni.deviceAuth.asked, hasLength(2));

    // Before Android 11, another screen asks for the code: coming back from it
    // without an answer must not ask for ever.
    zeni.deviceAuth.answer = null;
    await zeni.tap('Unlock');
    expect(zeni.deviceAuth.asked, hasLength(3));
    await zeni.leaveFor(const Duration(seconds: 20));
    expect(zeni.deviceAuth.asked, hasLength(3));
    await zeni.see(locked);
  });

  testWidgets('without a screen lock any more, the app opens', (tester) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    zeni.deviceAuth.answer = DeviceAuthResult.unavailable;
    await zeni.relaunch();
    await zeni.see(month);
    // Nothing is asked from then on.
    zeni.deviceAuth.asked.clear();
    await zeni.relaunch();
    expect(zeni.deviceAuth.asked, isEmpty);
  });

  testWidgets('back leaves the app, not the page behind the lock', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    Iterable<Object?> handlesBack() => [
      for (final call in calls)
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack')
          call.arguments,
    ];

    final zeni = await ZeniTester.start(tester, locks: true);
    await zeni.openTab('Accounts');
    await zeni.tap('Compte courant');
    expect(handlesBack().last, isTrue);

    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(hours: 1));
    expect(handlesBack().last, isFalse);
    calls.clear();
    await zeni.back();
    expect([for (final call in calls) call.method], ['SystemNavigator.pop']);

    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tap('Unlock');
    expect(handlesBack().last, isTrue);
    await zeni.see('€1,782.92');
    await zeni.back();
    await zeni.see('Net worth');
  });

  testWidgets('a link opened behind the lock waits for the owner', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.openLink('/dev/invite?t=${DemoHousehold.invitationToken}');
    await zeni.see(locked);
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tap('Unlock');
    await zeni.see('Join a shared space');
  });

  testWidgets('signed out, there is nothing to lock', (tester) async {
    final zeni = await ZeniTester.start(tester, locks: true, signedIn: false);
    expect(zeni.deviceAuth.asked, isEmpty);
    await zeni.tap('Continue with Google');
    await zeni.see(month);
    expect(zeni.deviceAuth.asked, isEmpty);

    // The session ends by itself behind the lock.
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.see(locked);
    await zeni.server.client.auth.signOut();
    await zeni.settle();
    await zeni.see('Continue with Google');
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.see('Continue with Google');
  });
}
