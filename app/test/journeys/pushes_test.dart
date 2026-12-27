import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/platform/pushes.dart';

import '../support/demo_household.dart';
import '../support/fake_platform.dart';
import '../support/fake_postgrest.dart' show FakePostgrestError;
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// The alerts that reach the phone while the app is closed.
void main() {
  /// A phone whose user has not said anything about the notifications yet.
  FakePushes silent({PushStatus answer = PushStatus.on}) => FakePushes()
    ..current = PushStatus.off
    ..answer = answer;

  group('the phone', () {
    testWidgets('is known in the language of its user', (tester) async {
      final zeni = await ZeniTester.start(tester);
      expect(zeni.server.phones, {'installation': 'en'});
      expect(zeni.pushes.channel, 'Alerts');

      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Language');
      await zeni.tap('Français');
      expect(zeni.server.phones, {'installation': 'fr'});
      expect(zeni.pushes.channel, 'Alertes');
    });

    testWidgets('is told to the server once, not at each sync', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      expect(
        zeni.server.calls.where((name) => name == 'register_device'),
        hasLength(1),
      );
    });

    testWidgets('is unknown until someone signs in', (tester) async {
      final zeni = await ZeniTester.start(tester, signedIn: false);
      expect(zeni.pushes.channel, isNull);
      await zeni.tap('Continue with Google');
      await zeni.see('Hello Camille');
      expect(zeni.server.phones, {'installation': 'en'});
    });

    testWidgets('is forgotten when its user signs out', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.pushes.isClear = false;
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Sign out');
      await zeni.see('Continue with Google');
      expect(zeni.server.phones, isEmpty);
      expect(zeni.pushes.channel, isNull);
      expect(zeni.pushes.isClear, isTrue);
    });

    testWidgets('is forgotten later when its user signs out offline', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.loseNetwork();
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Sign out');
      await zeni.see('Continue with Google');
      expect(zeni.pushes.channel, 'Alerts');

      await zeni.findNetwork();
      expect(zeni.pushes.channel, isNull);
    });

    testWidgets('is forgotten at the next launch at the latest', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.loseNetwork();
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Sign out');
      zeni.pushes.isReachable = true;
      await zeni.relaunch();
      await zeni.see('Continue with Google');
      expect(zeni.pushes.channel, isNull);
    });

    testWidgets('does not keep who signs out waiting', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tapIcon('Profile and settings');
      await zeni.scrollTo(find.text('Sign out'));
      zeni.server.latency = const Duration(minutes: 1);
      await tester.tap(find.text('Sign out'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      zeni
        ..dontSee('Sign out')
        ..server.latency = Duration.zero;
      await zeni.wait(const Duration(minutes: 2));
      await zeni.see('Continue with Google');
      expect(zeni.pushes.channel, isNull);
    });

    testWidgets('is told again when the first try fails', (tester) async {
      final server = FakeSupabase();
      server.failures['register_device'] = const FakePostgrestError(
        '57014',
        'statement timeout',
      );
      final zeni = await ZeniTester.start(tester, server: server);
      expect(server.phones, isEmpty);
      server.failures.clear();
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      expect(server.phones, {'installation': 'en'});
    });

    testWidgets('follows the settings of Android', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.pushes.current = PushStatus.off;
      await zeni.leaveFor(const Duration(seconds: 20));
      expect(zeni.pushes.channel, isNull);

      zeni.pushes.current = PushStatus.on;
      await zeni.leaveFor(const Duration(seconds: 20));
      expect(zeni.pushes.channel, 'Alerts');
    });
  });

  group('the offer', () {
    testWidgets('turns the alerts on, and is not made again', (tester) async {
      final zeni = await ZeniTester.start(tester, pushes: silent());
      expect(zeni.pushes.channel, isNull);
      await zeni.see('Never miss a thing');
      await zeni.tap('Turn on');
      expect(zeni.pushes.questions, 1);
      expect(zeni.server.phones, {'installation': 'en'});
      zeni.dontSee('Never miss a thing');

      zeni.pushes.current = PushStatus.off;
      await zeni.relaunch();
      await zeni.see('To do');
      zeni.dontSee('Never miss a thing');
    });

    testWidgets('can be declined without any question', (tester) async {
      final zeni = await ZeniTester.start(tester, pushes: silent());
      await zeni.see('Never miss a thing');
      await zeni.tapIcon('No thanks');
      zeni.dontSee('Never miss a thing');
      expect(zeni.pushes.questions, 0);
      await zeni.relaunch();
      await zeni.see('To do');
      zeni.dontSee('Never miss a thing');
    });

    testWidgets('leaves another way to turn them on', (tester) async {
      final zeni = await ZeniTester.start(
        tester,
        pushes: silent(answer: PushStatus.off),
      );
      await zeni.tap('Turn on');
      zeni.dontSee('Never miss a thing');
      expect(zeni.server.phones, isEmpty);

      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Alerts');
      await zeni.see('Your phone does not show these alerts');
      zeni.pushes.answer = PushStatus.on;
      await zeni.tap('Turn on');
      zeni.dontSee('Your phone does not show these alerts');
      expect(zeni.server.phones, {'installation': 'en'});
    });

    testWidgets('is not made where nothing can be received', (tester) async {
      final zeni = await ZeniTester.start(
        tester,
        pushes: FakePushes()..current = PushStatus.unavailable,
      );
      await zeni.see('To do');
      zeni.dontSee('Never miss a thing');
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Alerts');
      await zeni.see('Tell me when…');
      zeni.dontSee('Your phone does not show these alerts');
    });

    testWidgets('waits for a server that knows the alerts', (tester) async {
      final server = FakeSupabase()
        ..missing.addAll(const ['notification_settings', 'register_device']);
      final zeni = await ZeniTester.start(
        tester,
        server: server,
        pushes: silent(),
      );
      await zeni.see('To do');
      zeni.dontSee('Never miss a thing');
    });
  });

  group('a notification', () {
    /// The server notices that the budget of the restaurants is over, and
    /// tells the phone.
    String notice(FakeSupabase server, {String id = 'pushed'}) {
      server.data.notifications.add({
        ...server.data.notifications.firstWhere(
          (row) => row['id'] == 'notification-2',
        ),
        'id': id,
        'created_at': server.data.today
            .add(const Duration(hours: 9, minutes: 59))
            .toUtc()
            .toIso8601String(),
        'read_at': null,
      });
      return id;
    }

    testWidgets('opens what it is about when the app was closed', (
      tester,
    ) async {
      final server = FakeSupabase();
      final pushes = FakePushes()
        ..isClear = false
        ..tap(notice(server));
      final zeni = await ZeniTester.start(
        tester,
        server: server,
        pushes: pushes,
      );
      await zeni.see('The last months');
      await zeni.see('Restaurants');
      expect(pushes.isClear, isTrue);

      await zeni.back();
      await zeni.see('Activity');
      await zeni.see('Restaurants: 100% of the budget');
      await zeni.back();
      await zeni.see('Hello Camille');
    });

    testWidgets('waits for the sync that brings it', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.latency = const Duration(seconds: 3);
      zeni.pushes.tap(notice(zeni.server));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      zeni
        ..dontSee('The last months')
        ..server.latency = Duration.zero;
      await zeni.wait(const Duration(seconds: 10));
      await zeni.see('The last months');
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('opens above any page, sheet or dialog', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Transactions');
      await zeni.tap('Le Comptoir');
      await zeni.see('Previous times');
      zeni.pushes.tap(notice(zeni.server));
      await zeni.settle();
      await zeni.see('The last months');
      zeni.dontSee('Previous times');

      await zeni.tapIcon('Edit the budget');
      await zeni.see('Monthly limit');
      zeni.pushes.tap(notice(zeni.server, id: 'other'));
      await zeni.settle();
      await zeni.see('The last months');
      zeni.dontSee('Monthly limit');
    });

    testWidgets('follows another one', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.pushes.tap('notification-2');
      await zeni.settle();
      await zeni.see('The last months');
      await zeni.back();
      await zeni.see('Activity');
      zeni.pushes.tap('notification-3');
      await zeni.settle();
      await zeni.see('Label from the bank');
    });

    testWidgets('waits behind the lock', (tester) async {
      final server = FakeSupabase();
      final pushes = FakePushes()..tap(notice(server));
      final zeni = await ZeniTester.start(
        tester,
        server: server,
        pushes: pushes,
        locks: true,
      );
      await zeni.see('The last months');
      expect(zeni.deviceAuth.asked, ['Unlock Zeni']);
    });

    testWidgets('waits for who has to sign in', (tester) async {
      final server = FakeSupabase();
      final pushes = FakePushes()..tap(notice(server));
      final zeni = await ZeniTester.start(
        tester,
        server: server,
        pushes: pushes,
        signedIn: false,
      );
      await zeni.tap('Continue with Google');
      await zeni.see('The last months');
    });

    testWidgets('opens offline when the phone knows it', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.loseNetwork();
      zeni.pushes.tap('notification-2');
      await zeni.settle();
      await zeni.see('The last months');
    });

    testWidgets('that is gone leaves the user on the activity', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.pushes.tap('unknown');
      await zeni.settle();
      await zeni.see('Activity');
      await zeni.see('Earlier');
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('does not pull back who has moved on', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.latency = const Duration(seconds: 3);
      zeni.pushes.tap(notice(zeni.server));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byTooltip('Choose my alerts'));
      await tester.pump(const Duration(seconds: 1));
      zeni.server.latency = Duration.zero;
      await zeni.wait(const Duration(seconds: 10));
      await zeni.see('Tell me when…');
      zeni.dontSee('The last months');
    });

    testWidgets('about a transaction that is on its way waits for it', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester);
      final data = zeni.server.data;
      final bike = data.addTransaction(
        'bike',
        DemoHousehold.checking,
        data.today,
        'CB CYCLES DU PARC LYON',
        -89000,
        'uncategorized',
      );
      data.notifications.add({
        'id': 'pushed',
        'space_id': DemoHousehold.meSpace,
        'kind': 'large_expense',
        'payload': {
          'transaction_id': 'bike',
          'account_id': DemoHousehold.checking,
          'label': 'CB CYCLES DU PARC LYON',
          'amount_cents': -89000,
          'currency': 'EUR',
          'booked_on': bike['booked_at'],
        },
        'created_at': data.today
            .add(const Duration(hours: 9, minutes: 59))
            .toUtc()
            .toIso8601String(),
        'read_at': null,
      });
      zeni.pushes.tap('pushed');
      await zeni.settle();
      await zeni.see('Label from the bank');
      await zeni.see('CB CYCLES DU PARC LYON');
    });
  });
}
