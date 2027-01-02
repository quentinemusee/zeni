import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/demo_household.dart';
import '../support/zeni_tester.dart';

/// Hands faster than the screens, and answers that come too late.
void main() {
  setUpAll(loadPhoneFonts);

  final invitation = '/dev/invite?t=${DemoHousehold.invitationToken}';

  testWidgets('a sheet opened while a page leaves goes with the tabs', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(tester.getCenter(find.text('Available')));
    await tester.pump(const Duration(milliseconds: 50));
    await zeni.openLink(invitation);
    await zeni.see('Join a shared space');
    // There is nothing to go back to.
    await zeni.back();
    await zeni.see('Join a shared space');
  });

  testWidgets('two fingers open one page', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await tester.tap(find.byTooltip('Profile and settings'));
    await tester.tap(find.byTooltip('Activity, 3 new'));
    await zeni.settle();
    await zeni.see('Security');
    await zeni.back();
    await zeni.see('Hello Camille');
  });

  testWidgets('a notification left at once opens nothing', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.pushes.tap('notification-5');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Activity'), findsOneWidget);
    // What it is about is only found while the page is leaving.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 20));
    await zeni.settle();
    await zeni.see('Hello Camille');
  });

  testWidgets('what a notification is about does not cover the page opened '
      'meanwhile', (tester) async {
    final zeni = await ZeniTester.start(tester);
    // The bank took the transaction back, and gives it again later.
    final rows = zeni.server.data.transactions;
    final rent = rows.firstWhere(
      (row) => row['id'] == '2026-12-05-prlv-sepa-regie-du-rhone-loyer',
    );
    rows.remove(rent);
    await zeni.leaveFor(const Duration(hours: 1));
    rows.add(rent);
    await zeni.tapIcon('Activity, 3 new');
    zeni.server.latency = const Duration(seconds: 2);
    zeni.realtime.push();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Large expense: €780.00'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Choose my alerts'));
    await tester.pump(const Duration(seconds: 1));
    zeni.server.latency = Duration.zero;
    await zeni.wait(const Duration(seconds: 10));
    await zeni.see('Tell me when…');
    zeni.dontSee('Label from the bank');
  });

  testWidgets('a change in a group shows, even when a link hides the tabs '
      'before its answer', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Maison');
    zeni.server.latency = const Duration(milliseconds: 500);
    await tester.tap(find.byTooltip('Accept'));
    await tester.pump(const Duration(milliseconds: 50));
    await zeni.openLink('/dev/bank/return?error=access_denied&state=state-1');
    zeni.server.latency = Duration.zero;
    await zeni.wait(const Duration(seconds: 5));
    // The phone already knows it: nothing more has to come.
    await zeni.loseNetwork();
    await zeni.tap('Back to accounts');
    await zeni.openTab('Home');
    zeni.dontSee('Alex Martin suggests a change');
    await zeni.openTab('Budget');
    await zeni.see('Home maintenance');
  });

  group('what the server answers right after Back closes nothing else:', () {
    /// Goes back while the server works on what [action] started, and lets the
    /// answer come while the screen is still leaving.
    Future<void> leaveAfter(ZeniTester zeni, Finder action) async {
      const work = Duration(milliseconds: 500);
      const moment = Duration(milliseconds: 20);
      zeni.server.latency = work;
      await zeni.tester.tap(action);
      await zeni.turn(moment);
      zeni.server.latency = Duration.zero;
      await zeni.tester.pump(work - moment * 3);
      await zeni.tester.binding.handlePopRoute();
      for (var i = 0; i < 8; i++) {
        await zeni.turn(moment);
      }
      await zeni.settle();
    }

    testWidgets('a category created', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Transactions');
      await zeni.tapIcon('Change the category');
      await zeni.type('Find or create a category', 'Lunch');
      await zeni.tap('Create “Lunch”');
      await leaveAfter(zeni, find.text('Save'));
      // Back closed the form: the list of the categories is still there.
      await zeni.back();
      await zeni.see('Transactions');
    });

    testWidgets('a limit saved', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Budget');
      await zeni.tap('Restaurants');
      await zeni.tapIcon('Edit the budget');
      await zeni.type('Monthly limit', '100');
      await leaveAfter(zeni, find.text('Save'));
      // Still on the page of the budget, not on the first tab.
      await zeni.see('€35.11 left');
      await zeni.see('The last months');
    });
  });

  testWidgets('a form that is saved takes away what was opened above it '
      'meanwhile', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Limit a spending');
    await zeni.tap('What to limit?');
    await zeni.tap('Health');
    await zeni.type('Monthly limit', '50');
    zeni.server.latency = const Duration(seconds: 1);
    await tester.tap(find.text('Save'));
    await zeni.turn(const Duration(milliseconds: 100));
    await tester.tap(find.text('Health'));
    await zeni.turn(const Duration(milliseconds: 400));
    expect(find.byType(BottomSheet), findsOneWidget);
    await zeni.wait(const Duration(seconds: 5));
    expect(find.byType(BottomSheet), findsNothing);
    await zeni.see('By category');
    await zeni.see('Health');
  });

  testWidgets('a form tells that it is saving, and sends it once', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    await zeni.tap('Manual account');
    await zeni.type('Name', 'Tirelire');
    await zeni.type('Balance', '120.50');
    zeni.server.latency = const Duration(seconds: 1);
    // Both taps come before the next frame.
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'));
    await zeni.turn(const Duration(milliseconds: 100));
    expect(find.text('Saving…'), findsOneWidget);
    await zeni.wait(const Duration(seconds: 5));
    await zeni.see('Tirelire');
    expect(
      zeni.server.calls.where((call) => call == 'create_manual_account'),
      hasLength(1),
    );
  });

  testWidgets('every page tells that the server is at work, when it is slow', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    final working = find.bySemanticsLabel('One moment…');
    zeni.server.latency = const Duration(seconds: 2);
    await tester.tap(find.text('Reconnect'));
    await zeni.turn(const Duration(milliseconds: 400));
    await tester.tap(find.text('Browser'));
    await zeni.turn(const Duration(milliseconds: 100));
    // Most answers come before one wonders.
    expect(working, findsNothing);
    await zeni.turn(const Duration(milliseconds: 500));
    expect(working, findsOneWidget);
    await zeni.wait(const Duration(seconds: 3));
    expect(working, findsNothing);
    expect(zeni.links.opened, hasLength(1));
  });

  group('two quick taps make', () {
    /// Taps [button] twice before the next frame.
    Future<void> tapTwice(ZeniTester zeni, Finder button) async {
      zeni.server.latency = const Duration(seconds: 1);
      await zeni.tester.tap(button);
      await zeni.tester.tap(button);
      await zeni.wait(const Duration(seconds: 10));
      // Nothing went wrong either.
      expect(find.byType(SnackBar), findsNothing);
    }

    Iterable<String> sent(ZeniTester zeni, String function) =>
        zeni.server.calls.where((call) => call == function);

    testWidgets('one invitation', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await zeni.tap('Shared space');
      await tapTwice(zeni, find.text('Invite'));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(sent(zeni, 'create_space_invitation'), hasLength(1));
    });

    testWidgets('one way in', (tester) async {
      final zeni = await ZeniTester.start(tester, signedIn: false);
      await tapTwice(zeni, find.text('Continue with Google'));
      await zeni.see('Hello Camille');
      expect(sent(zeni, 'token'), hasLength(1));
    });

    testWidgets('one answer to the others', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await tapTwice(zeni, find.byTooltip('Accept'));
      zeni.dontSee('Alex Martin suggests a change');
      expect(sent(zeni, 'respond_to_request'), hasLength(1));
    });

    testWidgets('one common account', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await zeni.tap('Shared space');
      final account = find.bySemanticsLabel(
        'Compte courant: account of the group',
      );
      await zeni.scrollTo(account);
      await tapTwice(zeni, account);
      expect(sent(zeni, 'share_account'), hasLength(1));
    });

    testWidgets('one copy of a category', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await zeni.openTab('Transactions');
      await zeni.tapIcon('Show menu');
      await zeni.tap('Categories');
      await zeni.tap('Jardin');
      await zeni.tap('Outils');
      await tapTwice(zeni, find.text('Add to my categories'));
      await zeni.see('In your categories');
      // Jardin, then Outils.
      expect(sent(zeni, 'create_category'), hasLength(2));
    });

    testWidgets('one part of a split leave', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await zeni.tap('Split');
      for (var i = 0; i < 2; i++) {
        await zeni.tap('Add a part');
      }
      expect(find.byType(TextField), findsNWidgets(3));
      await tapTwice(zeni, find.byTooltip('Delete').last);
      expect(find.byType(TextField), findsNWidgets(2));
    });
  });

  group('the next session starts without', () {
    /// Goes on at once, without waiting for what was started.
    Future<void> rush(ZeniTester zeni, Finder target) async {
      await zeni.tester.tap(target.hitTestable().first);
      for (var i = 0; i < 5; i++) {
        await zeni.turn(const Duration(milliseconds: 100));
      }
    }

    /// Signs out and in again before the answer to what was started.
    Future<void> signInAgain(ZeniTester zeni) async {
      zeni.server.latency = Duration.zero;
      await rush(zeni, find.text('Home'));
      await rush(zeni, find.byTooltip('Profile and settings'));
      await zeni.scrollTo(find.text('Sign out'));
      await rush(zeni, find.text('Sign out'));
      await rush(zeni, find.text('Continue with Google'));
      expect(find.text('Hello Camille'), findsOneWidget);
      await zeni.wait(const Duration(seconds: 20));
      await zeni.see('Hello Camille');
      await zeni.see('€1,438.40 spent of €1,900');
    }

    testWidgets('what the banks tell to the last one', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Accounts');
      zeni.server.latency = const Duration(seconds: 10);
      await tester.fling(find.text('Net worth'), const Offset(0, 300), 1000);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await signInAgain(zeni);
      expect(zeni.server.calls, contains('bank-sync'));
    });

    testWidgets('a change saved by the last one', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Accounts');
      await zeni.tap('Livret A');
      await zeni.tapIcon('Account options');
      await zeni.tap('Change type');
      zeni.server.latency = const Duration(seconds: 10);
      await rush(zeni, find.text('Current account'));
      await signInAgain(zeni);
      await zeni.openTab('Accounts');
    });
  });
}
