import 'package:flutter_test/flutter_test.dart';

import '../support/demo_household.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Learning what happened, and going straight to it.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Activity, 3 new');
    return zeni;
  }

  /// How many notifications are new for the server.
  int unread(ZeniTester zeni) => zeni.server.data.notifications
      .where((row) => row['read_at'] == null)
      .length;

  /// The server notices a third month of [label].
  void notice(ZeniTester zeni, String label) {
    final data = zeni.server.data;
    data.notifications.add({
      ...data.notifications.lastWhere(
        (row) => row['kind'] == 'new_subscription',
      ),
      'id': 'notification-$label',
      'payload': {
        'transaction_id': '2026-11-17-prlv-netflix-com',
        'label': label,
        'amount_cents': -999,
        'currency': 'EUR',
      },
      'created_at': DateTime(2026, 12, 16, 9, 30).toUtc().toIso8601String(),
      'read_at': null,
    });
  }

  testWidgets('what is new stays apart until the user leaves', (tester) async {
    final zeni = await open(tester);
    await zeni.see('New');
    await zeni.see('Restaurants: 100% of the budget');
    await zeni.see('Earlier');
    await zeni.see('New subscription');
    expect(unread(zeni), 0);

    await zeni.back();
    await zeni.see('Hello Camille');
    await zeni.tapIcon('Activity');
    await zeni.see('Restaurants: 100% of the budget');
    zeni
      ..dontSee('New')
      ..dontSee('Earlier');
  });

  testWidgets('a budget opens on the month it is about', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Leisure: 80% of the budget');
    await zeni.see('November');
    await zeni.see('The last months');
    await zeni.back();
    await zeni.tap('Restaurants: 100% of the budget');
    await zeni.see('December');
    await zeni.see('€4.89 over');
  });

  testWidgets('a bank is reconnected from its reminder', (tester) async {
    final zeni = await open(tester);
    await zeni.see('Reconnect this bank to keep receiving its transactions.');
    await zeni.tap(RegExp('^Néo Banque: the link expires on Dec.21'));
    await zeni.tap('Browser');
    await zeni.openLink('/dev/bank/return?code=code-1&state=state-1');
    await zeni.see('Net worth');

    // The page is still where it was left, and knows what happened since.
    await zeni.openTab('Home');
    await zeni.see('Reconnected since');
    await zeni.tap(RegExp('^Néo Banque: the link expires on Dec.21'));
    await zeni.see('Net worth');
  });

  testWidgets('a request opens its space', (tester) async {
    final zeni = await open(tester);
    await zeni.see(RegExp('^Maison · Budget Home maintenance'));
    await zeni.tap('Alex Martin suggests a change');
    await zeni.see('Waiting for agreement');
    await zeni.tapIcon('Accept');
    await zeni.back();
    // It was answered, and says so.
    await zeni.see(RegExp('^Maison · Budget Home maintenance.* · Applied'));
    await zeni.back();
    await zeni.see('Shared space');
  });

  testWidgets('an expense opens in its own space', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Maison');
    await zeni.tapIcon('Activity, 3 new');
    await zeni.tap('Large expense: €780.00');
    await zeni.see('Label from the bank');
    await zeni.see('Régie du Rhône');
    await zeni.back();
    await zeni.tap('Netflix: €13.49 a month');
    await zeni.see('Label from the bank');
    await zeni.back();
    await zeni.back();
    await zeni.see('€1,438.40 spent of €1,900');
  });

  testWidgets('what is gone since says so', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.data.transactions.removeWhere(
      (row) => row['id'] == '2026-12-05-prlv-sepa-regie-du-rhone-loyer',
    );
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.tapIcon('Activity, 3 new');
    await zeni.tap('Large expense: €780.00');
    await zeni.see('This item no longer exists.');
  });

  testWidgets('a new line comes by itself', (tester) async {
    final zeni = await ZeniTester.start(tester);
    notice(zeni, 'FITNESS PARK');
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.tapIcon('Activity, 4 new');
    await zeni.see('Fitness Park: €9.99 a month');
    await zeni.see('9:30\u202fAM');

    // It is read as soon as it shows, and new none the less.
    notice(zeni, 'CLOUD PLUS');
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see('Cloud Plus: €9.99 a month');
    await zeni.see('New');
    expect(unread(zeni), 0);
  });

  testWidgets('without a network, what is new waits to be read', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    await zeni.tapIcon('Activity, 3 new');
    await zeni.see('New');
    await zeni.see('Alex Martin suggests a change');
    expect(unread(zeni), 3);

    await zeni.findNetwork();
    expect(unread(zeni), 0);
    await zeni.see('New');
    await zeni.back();
    expect(find.byTooltip('Activity'), findsOneWidget);
  });

  testWidgets('nothing happened yet: the alerts can be chosen', (tester) async {
    final server = FakeSupabase();
    server.data.notifications.clear();
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tapIcon('Activity');
    await zeni.see('Nothing to report');
    await zeni.tap('Choose my alerts');
    await zeni.see('Tell me when…');
    await zeni.back();
    await zeni.see('Nothing to report');
  });

  testWidgets('hidden amounts stay hidden', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Hide the amounts');
    await zeni.tapIcon('Activity, 3 new');
    await zeni.see('Large expense: ••••');
    zeni.dontSee(RegExp(r'€\d'));
  });

  testWidgets('an older server has no alerts, and the app does without', (
    tester,
  ) async {
    final server = FakeSupabase()..missing.add('notification_settings');
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('Hello Camille');
    expect(find.byTooltip(RegExp('^Activity')), findsNothing);
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Security');
    zeni.dontSee('Alerts');
    await zeni.back();
    await zeni.openTab('Budget');
    await zeni.tap('Restaurants');
    await zeni.see('The last months');
    zeni.dontSee('Alerts');
  });

  testWidgets('someone who left is still named', (tester) async {
    final server = FakeSupabase();
    final request = server.data.notifications.firstWhere(
      (row) => row['kind'] == 'change_request',
    );
    request['payload'] = {
      ...request['payload']! as Map<String, Object?>,
      'author_name': null,
      'request_id': 'unknown',
    };
    expect(request['space_id'], DemoHousehold.homeSpace);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tapIcon('Activity, 3 new');
    await zeni.see('A former member suggests a change');
    await zeni.see('Maison');
  });
}
