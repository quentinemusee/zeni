import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/home/presentation/month_section.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

const _failed = "Your data couldn't be refreshed";

/// Takes [accounts] away, with all that came from them.
void _remove(FakeSupabase server, Set<Object?> accounts) {
  final data = server.data
    ..accounts.removeWhere((row) => accounts.contains(row['id']))
    ..visibilities.removeWhere((row) => accounts.contains(row['account_id']))
    ..accountSources.removeWhere((row) => accounts.contains(row['account_id']))
    ..transactions.removeWhere((row) => accounts.contains(row['account_id']));
  final kept = {for (final row in data.transactions) row['id']};
  bool isGone(Row row) => !kept.contains(row['transaction_id']);
  data
    ..splits.removeWhere(isGone)
    ..sharedExpenses.removeWhere(isGone)
    ..settlements.clear();
}

/// Leaves a group that has just started: its members show nothing there yet.
void _emptyGroup(FakeSupabase server) {
  const home = DemoHousehold.homeSpace;
  _remove(server, const {DemoHousehold.joint, DemoHousehold.partnerAccount});
  server.data
    ..visibilities.clear()
    ..budgets.removeWhere((row) => row['space_id'] == home)
    ..goals.removeWhere((row) => row['space_id'] == home)
    ..provisions.removeWhere((row) => row['space_id'] == home);
}

/// Opening the app: signing in, the first sync, coming back later.
void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('signing in opens on the month', (tester) async {
    final zeni = await ZeniTester.start(tester, signedIn: false);
    await zeni.see('Your budget, alone or together.');

    await zeni.tap('Continue with Google');
    await zeni.see('Hello Camille');
    await zeni.see('€1,438.40 spent of €1,900');
    await zeni.see('All transactions');
  });

  testWidgets('the icons of the phone show around every page, by day and by '
      'night', (tester) async {
    for (final brightness in Brightness.values) {
      final zeni = await ZeniTester.start(tester, brightness: brightness);
      final icons = brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light;
      void check(
        String page, {
        required bool scrollsBehind,
        Brightness? buttons,
      }) {
        final bars = SystemChrome.latestStyle!;
        final reason = 'on the $page (${brightness.name})';
        expect(
          bars.systemNavigationBarContrastEnforced,
          scrollsBehind,
          reason: reason,
        );
        for (final color in [
          bars.statusBarColor,
          bars.systemNavigationBarColor,
        ]) {
          expect(color?.a, 0, reason: reason);
        }
        expect(bars.statusBarIconBrightness, icons, reason: reason);
        expect(
          bars.systemNavigationBarIconBrightness,
          buttons ?? icons,
          reason: reason,
        );
      }

      check('home page', scrollsBehind: false);
      await zeni.tap('8 transactions to sort');
      check('quick sort', scrollsBehind: true);
      await zeni.tap('Restaurants');
      // The bar that offers to undo has the colours of the other mode.
      check('quick sort, undo', scrollsBehind: false, buttons: brightness);
      await zeni.back();
      await zeni.tapIcon('Profile and settings');
      check('settings', scrollsBehind: true);
      await zeni.loseNetwork();
      check('settings without a network', scrollsBehind: false);
      await zeni.tap('Sign out');
      check('sign-in page', scrollsBehind: false);
    }
  });

  testWidgets('signing out hides everything, and another sign-in brings it '
      'back', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Previous period');
    await zeni.openTab('Home');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Sign out');
    await zeni.see('Continue with Google');
    zeni.dontSee('Hello Camille');

    await zeni.tap('Continue with Google');
    await zeni.see('Hello Camille');
    await zeni.see('€1,438.40 spent of €1,900');
    // Nothing is left of what the last session was looking at.
    await zeni.openTab('Transactions');
    await zeni.see('December');
  });

  testWidgets('without a network, the first launch says so and tries again', (
    tester,
  ) async {
    const offline = 'No connection. Check your network and try again.';
    final server = FakeSupabase()..offline = true;
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see(offline);
    // Nothing waits for ever for what cannot come.
    await zeni.openTab('Budget');
    await zeni.see(offline);

    // One answer is enough for all.
    server.offline = false;
    await zeni.tapOn(find.text('Retry').first);
    await zeni.see('Restaurants');
    zeni.dontSee(offline);
    await zeni.openTab('Home');
    await zeni.see('Hello Camille');
    await zeni.see('€1,438.40 spent of €1,900');
  });

  testWidgets('without a network, signing out works and signing in says so', (
    tester,
  ) async {
    const offline = 'No connection. Check your network and try again.';
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    zeni.server.offline = true;
    await zeni.tap('Sign out');
    await zeni.see('Continue with Google');
    zeni.dontSee(offline);

    await zeni.tap('Continue with Google');
    await zeni.see(offline);
    zeni.server.offline = false;
    await zeni.tap('Continue with Google');
    await zeni.see('Hello Camille');
  });

  testWidgets('a session the server ended asks to sign in again', (
    tester,
  ) async {
    const ended = 'Your session has expired. Please sign in again.';
    final zeni = await ZeniTester.start(tester);
    zeni.server.knowsSession = false;
    await zeni.server.client.auth.setInitialSession(
      FakeSupabase.session(expired: true),
    );
    await zeni.leaveFor(const Duration(days: 40));
    await zeni.see('Continue with Google');
    await zeni.see(ended);
    zeni.dontSee('Hello Camille');

    await zeni.tap('Continue with Google');
    await zeni.see('Hello Camille');
    await zeni.see('All transactions');
  });

  testWidgets('without any account, the app starts by linking a bank', (
    tester,
  ) async {
    final server = FakeSupabase();
    server.data
      ..accounts.clear()
      ..connections.clear()
      ..transactions.clear()
      ..splits.clear()
      ..sharedExpenses.clear()
      ..settlements.clear()
      ..visibilities.clear()
      ..accountSources.clear();
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('Welcome to Zeni');

    await zeni.tap('Link a bank');
    await zeni.see('Choose your bank');
    await zeni.type('Search for a bank', 'midi');
    zeni.dontSee('Banque des Alpes');
    await zeni.tap('Banque du Midi');
    await zeni.tap('My bank app');
    await zeni.see('Continue with your bank');
    expect(zeni.links.opened.single.inBrowser, isFalse);

    await zeni.openLink('/dev/bank/return?code=code-1&state=state-1');
    await zeni.see('Bank linked');
    await zeni.see('Compte chèques');
    await zeni.openTab('Home');
    zeni.dontSee('Welcome to Zeni');
    await zeni.see('Compte chèques');
  });

  testWidgets('an app newer than the server brings every space', (
    tester,
  ) async {
    final server = FakeSupabase()..missing.addAll(FakeSupabase.sinceTheTesters);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('€1,438.40 spent of €1,900');
    zeni.dontSee(_failed);

    // Even the one that has not been shown yet.
    await zeni.loseNetwork();
    await zeni.tap('Maison');
    await zeni.see('€286.79 of €300');
  });

  testWidgets('a group without any account tells how to bring some', (
    tester,
  ) async {
    final server = FakeSupabase()..missing.addAll(FakeSupabase.sinceTheTesters);
    _emptyGroup(server);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('Maison');
    await zeni.see('Accounts of the group');
    zeni.dontSee(_failed);

    // The phone remembers that there is none.
    await zeni.relaunch(closed: () => server.offline = true);
    await zeni.see('Accounts of the group');
    await zeni.see('No connection');
  });

  testWidgets('what the server refuses does not hold back the rest', (
    tester,
  ) async {
    final server = FakeSupabase();
    server.failures['notifications'] = const FakePostgrestError('XX000', '');
    _emptyGroup(server);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('€1,438.40 spent of €1,900');
    await zeni.see(_failed);
    await zeni.tap('Maison');
    await zeni.see('Accounts of the group');
    zeni.dontSee('Something went wrong. Please try again.');

    server.failures.clear();
    await zeni.tap('Retry');
    zeni.dontSee(_failed);
  });

  testWidgets('an account of an unknown currency holds nothing back', (
    tester,
  ) async {
    final server = FakeSupabase();
    final accounts = server.data.accounts;
    accounts.add({
      ...accounts.firstWhere((row) => row['id'] == DemoHousehold.online),
      'id': 'acc-new',
      'name': 'Compte neuf',
      'currency': null,
      'balance_cents': 0,
      'expected_balance_cents': null,
    });
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('€1,438.40 spent of €1,900');
    zeni
      ..dontSee(_failed)
      ..dontSee('Compte neuf');
  });

  testWidgets('a space without a current account has no month to show', (
    tester,
  ) async {
    final server = FakeSupabase();
    _remove(server, const {DemoHousehold.checking, DemoHousehold.online});
    server.data.provisions.clear();
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('Accounts');
    await zeni.see('Livret A');
    expect(find.byType(MonthSection), findsNothing);
    await zeni.openTab('Budget');
    await zeni.see('Restaurants');
  });

  testWidgets('back returns to the first tab before it leaves', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.see('All spending');
    await zeni.back();
    await zeni.see('Hello Camille');
  });

  testWidgets('coming back later fetches what is new, right away does not', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.calls.clear();
    await zeni.leaveFor(const Duration(minutes: 2));
    expect(zeni.server.calls, isEmpty);

    zeni.server.data.addTransaction(
      'later',
      DemoHousehold.checking,
      zeni.server.data.today,
      'CB GLACIER DES QUAIS',
      -650,
      'restaurants',
    );
    await zeni.leaveFor(const Duration(minutes: 10));
    expect(zeni.server.calls, isNotEmpty);
    await zeni.openTab('Transactions');
    await zeni.see(RegExp('Glacier des quais', caseSensitive: false));
  });

  testWidgets('a sync that fails keeps the figures and offers to retry', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.offline = true;
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.see('No connection');
    await zeni.see('€1,438.40 spent of €1,900');

    zeni.server
      ..offline = false
      ..calls.clear();
    await zeni.tap('Retry');
    expect(zeni.server.calls, isNotEmpty);
    zeni.dontSee('No connection');
  });
}
