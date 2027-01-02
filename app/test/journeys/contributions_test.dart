import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// What each member of a group pays into the joint account: who has, who has
/// not, and how they agree on it.
void main() {
  setUpAll(loadPhoneFonts);

  const home = DemoHousehold.homeSpace;
  const me = DemoHousehold.me;
  const alex = DemoHousehold.partner;

  /// The transfers of [name] to the joint account in December.
  Row transferOf(FakeSupabase server, String name) =>
      server.data.transactions.lastWhere(
        (row) => row['raw_label'] == 'VIR $name' && row['status'] == 'booked',
      );

  void forget(FakeSupabase server, Row transfer) {
    server.data.transactions.remove(transfer);
    server.data.splits.removeWhere(
      (split) => split['transaction_id'] == transfer['id'],
    );
  }

  Row receive(
    FakeSupabase server,
    String label,
    int cents, {
    DateTime? on,
    String? counterparty,
  }) => server.data.addTransaction(
    'received-$label',
    'acc-joint',
    on ?? DateTime(2026, 12, 4),
    label,
    cents,
    'income',
    counterparty: counterparty,
  );

  Future<ZeniTester> openHome(
    WidgetTester tester, {
    FakeSupabase? server,
  }) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('Maison');
    return zeni;
  }

  Future<ZeniTester> openContributions(
    WidgetTester tester, {
    FakeSupabase? server,
  }) async {
    final zeni = await openHome(tester, server: server);
    await zeni.tap('Shared space');
    await zeni.tap('Contributions');
    return zeni;
  }

  /// The parts of the last plan of the group.
  Object? sharesOf(ZeniTester zeni) =>
      zeni.server.data.contributionPlans.last['shares'];

  void trustAll(FakeSupabase server) {
    for (final member in server.data.members) {
      if (member['space_id'] == home) member['trust_all'] = true;
    }
  }

  group('a month', () {
    testWidgets('tells who paid, and opens their transfer', (tester) async {
      final zeni = await openHome(tester);
      await zeni.tap('Shared space');
      await zeni.see('December: 2 of 2 arrived');
      await zeni.tap('Contributions');
      await zeni.see('€1,000.00 of €1,000.00');
      await zeni.see('Camille Moreau (you)');
      await zeni.see('Arrived Dec 3');

      await zeni.tap('Alex Martin');
      await zeni.see('Contribution');
      await zeni.see('Alex Martin, for December');
    });

    testWidgets('comes with what it pays for, and the months before', (
      tester,
    ) async {
      final zeni = await openContributions(tester);
      await zeni.see('Planned each month');
      await zeni.tap('Groceries');
      await zeni.see('Monthly limit');
      await zeni.back();

      await zeni.tap('October');
      await zeni.see('Arrived Oct 3');
      // Nothing was asked in the summer.
      await zeni.tap('July');
      zeni.dontSee('Arrived Jul 3');
    });

    testWidgets('shows on the page of the joint account', (tester) async {
      final zeni = await openHome(tester);
      await zeni.tap('Compte joint');
      await zeni.tap('Contributions');
      await zeni.see('Arrived Dec 3');
    });
  });

  group('a split', () {
    testWidgets('follows the incomes, once both are known', (tester) async {
      final zeni = await openContributions(tester);
      await zeni.tapIcon('Change the split');
      await zeni.see('Who pays what?');
      await zeni.see('You plan €468.23 a month together');

      // Camille has not said what they earn: the question comes to them.
      await zeni.tap('By income');
      await zeni.see('Your monthly income');
      await zeni.tap('From your accounts: €2,450.00');
      await zeni.tap('Save');
      await zeni.see('Income: €2,450.00');
      await zeni.see('Income: €1,600.00');
      await zeni.see('€605.00');
      await zeni.see('€395.00');
      final profile = zeni.server.data.profiles.single;
      expect(profile['monthly_income_cents'], 245000);
      expect(profile['income_visible'], isTrue);

      await zeni.tap('Propose to the group');
      await zeni.see('Sent to the other members for agreement');
      await zeni.see(
        '€1,000.00 a month for the joint account, on day 5: '
        'Camille Moreau €605.00, Alex Martin €395.00',
      );
      expect(sharesOf(zeni), {me: 50000, alex: 50000});

      // Alex accepts on their phone: this month is over, the next one starts.
      zeni.server.answerAsAlex(accept: true);
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      expect(sharesOf(zeni), {me: 60500, alex: 39500});
      expect(
        zeni.server.data.contributionPlans.last['valid_from'],
        '2027-01-01',
      );
      zeni.dontSee('Waiting for agreement');
    });

    testWidgets('waits for the income the other did not share', (tester) async {
      final server = FakeSupabase();
      server.data.members.firstWhere(
        (row) => row['space_id'] == home && row['user_id'] == alex,
      )['monthly_income_cents'] = null;
      server.data.profiles.single
        ..['monthly_income_cents'] = 245000
        ..['income_visible'] = true;
      final zeni = await openContributions(tester, server: server);
      await zeni.tapIcon('Change the split');
      await zeni.tap('By income');
      await zeni.see(
        'Alex Martin has not shared an income yet. They can in their settings.',
      );
      // The parts stay as they were.
      expect(find.text('€500.00'), findsNWidgets(2));
    });

    testWidgets('is drawn with a finger, or typed', (tester) async {
      final server = FakeSupabase();
      trustAll(server);
      final zeni = await openContributions(tester, server: server);
      await zeni.tapIcon('Change the split');
      await zeni.drag(find.byType(Slider), const Offset(60, 0));
      zeni.dontSee('€500.00');

      await zeni.tap('Alex Martin');
      await zeni.type('Part of each month', '1200');
      await zeni.tap('Apply');
      await zeni.see('At most €1,000.00');
      await zeni.type('Part of each month', '420.50');
      await zeni.tap('Apply');
      await zeni.see('€420.50');
      await zeni.see('€579.50');

      await zeni.tap('Save');
      // Everyone trusts everyone: it applies at once.
      zeni.dontSee('Sent to the other members for agreement');
      final plan = zeni.server.data.contributionPlans.last;
      expect(plan['mode'], 'custom');
      expect(plan['shares'], {me: 57950, alex: 42050});
      expect(plan['valid_from'], '2027-01-01');
    });

    testWidgets('asks for another amount, on another day', (tester) async {
      final server = FakeSupabase();
      trustAll(server);
      final zeni = await openContributions(tester, server: server);
      await zeni.tapIcon('Change the split');
      await zeni.type('Needed each month', '1300');
      await zeni.see('€650.00');
      await zeni.tap('Transfers expected');
      await zeni.tap('28');
      await zeni.see(RegExp('^Day 28 of each month'));
      await zeni.tap('Save');
      final plan = zeni.server.data.contributionPlans.last;
      expect(plan['need_cents'], 130000);
      expect(plan['due_day'], 28);
      expect(plan['shares'], {me: 65000, alex: 65000});
    });

    testWidgets('is refused by the other', (tester) async {
      final zeni = await openContributions(tester);
      await zeni.tapIcon('Change the split');
      await zeni.type('Needed each month', '1300');
      await zeni.tap('Propose to the group');
      await zeni.see('Waiting for agreement');
      zeni.server.answerAsAlex(accept: false);
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      zeni.dontSee('Waiting for agreement');
      await zeni.see('€1,000.00 of €1,000.00');
      expect(sharesOf(zeni), {me: 50000, alex: 50000});
    });

    testWidgets('is not asked for any more', (tester) async {
      final server = FakeSupabase();
      trustAll(server);
      final zeni = await openContributions(tester, server: server);
      await zeni.tapIcon('Change the split');
      await zeni.tapIcon('Stop asking for contributions');
      await zeni.see(RegExp('^Ask nobody for anything any more'));
      await zeni.tap('Stop asking');
      expect(sharesOf(zeni), isNull);
      // What was paid stays, and it can start again.
      await zeni.see('Contributions');
    });
  });

  group('the first one', () {
    /// A group that never agreed on anything.
    FakeSupabase withoutPlan() =>
        FakeSupabase()..data.contributionPlans.clear();

    testWidgets('without a plan, a member still says who sent a transfer', (
      tester,
    ) async {
      final server = withoutPlan();
      final transfer = receive(
        server,
        'VIR GARAGE DUPUIS',
        11500,
        on: DateTime(2026, 12, 15),
      );
      final zeni = await openHome(tester, server: server);
      await zeni.openTab('Transactions');
      await zeni.tapOn(
        find
            .textContaining(RegExp('garage dupuis', caseSensitive: false))
            .first,
      );
      await zeni.see('It is not a contribution');
      await zeni.tap('Contribution');
      await zeni.tap('Alex Martin');
      expect(
        server.data.contributions.where(
          (row) => row['transaction_id'] == transfer['id'],
        ),
        [containsPair('user_id', alex)],
      );
    });

    testWidgets('starts from what comes in already', (tester) async {
      final server = withoutPlan();
      trustAll(server);
      final zeni = await openHome(tester, server: server);
      await zeni.tap('Shared space');
      await zeni.see('Who pays what into the joint account');
      await zeni.tap('Contributions');
      await zeni.see('What does each pay into the joint account?');
      await zeni.see(
        'From what you plan together, it needs €468.23 a month. '
        'In November, you paid €1,000.00 into it together.',
      );
      await zeni.tap('Propose a split');
      // What they plan, rounded up; or what they already pay, in one touch.
      expect(find.text('€235.00'), findsNWidgets(2));
      await zeni.tap('As in November: €1,000.00');
      expect(find.text('€500.00'), findsNWidgets(2));
      zeni.dontSee('As in November: €1,000.00');
      await zeni.see(
        'Day 3 of each month\nThe first ones are expected January 3.',
      );
      await zeni.tap('Save');

      // Nothing is asked before January.
      await zeni.see('January 2027');
      final plan = zeni.server.data.contributionPlans.single;
      expect(plan['valid_from'], '2027-01-01');
      expect(plan['due_day'], 3);
      await zeni.back();
      await zeni.see('From January 2027 on: €1,000.00 a month');
    });

    testWidgets('is asked to the others', (tester) async {
      final zeni = await openContributions(tester, server: withoutPlan());
      await zeni.tap('Propose a split');
      await zeni.tap('Propose to the group');
      await zeni.see('Waiting for agreement');
      zeni.dontSee('Propose a split');
      await zeni.back();
      await zeni.see('A proposal waits for an answer');
    });

    testWidgets('is answered from the home page', (tester) async {
      final server = withoutPlan();
      server.data.requests.add({
        ...server.data.requests.first,
        'id': 'request-contributions',
        'kind': 'contribution_plan',
        'payload': <String, Object?>{
          'mode': 'income_ratio',
          'need_cents': 100000,
          'computed_cents': 49000,
          'currency': 'EUR',
          'due_day': 5,
          'shares': <String, Object?>{me: 60000, alex: 40000},
        },
        'created_at': '2026-12-16T07:00:00Z',
        'space_request_votes': <Object?>[],
      });
      final zeni = await openHome(tester, server: server);
      const proposal =
          '€1,000.00 a month for the joint account, on day 5: '
          'Camille Moreau €600.00, Alex Martin €400.00';
      await zeni.see(proposal);
      await zeni.tapOn(
        find.descendant(
          of: find.ancestor(
            of: find.text(proposal, findRichText: true),
            matching: find.byType(ListTile),
          ),
          matching: find.byTooltip('Accept'),
        ),
      );
      zeni.dontSee(proposal);
      expect(sharesOf(zeni), {me: 60000, alex: 40000});
    });

    testWidgets('costs nothing while the server ignores it', (tester) async {
      final server = FakeSupabase()
        ..missing.addAll(const [
          'contribution_plans',
          'contribution_need',
          'contribution_months',
          'contribution_transfers',
        ]);
      final zeni = await openHome(tester, server: server);
      await zeni.tap('Shared space');
      zeni.dontSee('Contributions');
    });
  });

  group('a transfer nobody signed', () {
    /// Both parts of December arrived without a name.
    FakeSupabase withUnknown() {
      final server = FakeSupabase();
      for (final (index, name) in ['CAMILLE MOREAU', 'ALEX MARTIN'].indexed) {
        transferOf(server, name)
          ..['raw_label'] = 'VIR INSTANTANE ${index + 1}'
          ..['normalized_label'] = 'VIR INSTANTANE'
          ..['counterparty'] = null;
      }
      return server;
    }

    testWidgets('is given to who sent it, from the home page', (tester) async {
      final server = withUnknown();
      server.data.requests.clear();
      final zeni = await openHome(tester, server: server);
      await zeni.tap('Who sent this transfer?');
      await zeni.see('€500.00 received Dec 3 and 1 more');
      await zeni.see('€0.00 of €1,000.00');
      expect(find.text('Expected Dec 5'), findsNothing);

      await zeni.tapOn(find.widgetWithText(FilledButton, 'You'));
      // What the others sent under the same label follows: nothing is left
      // to ask about.
      zeni.dontSee('Who sent this transfer?');
      await zeni.see('€1,000.00 of €1,000.00');
      await zeni.back();
      zeni.dontSee('Who sent this transfer?');
    });

    testWidgets('may not be a contribution', (tester) async {
      final zeni = await openContributions(tester, server: withUnknown());
      await zeni.tap('It is not a contribution');
      await zeni.see('€0.00 of €1,000.00');
      zeni.dontSee('Who sent this transfer?');
    });

    testWidgets('is corrected from its details', (tester) async {
      final zeni = await openContributions(tester);
      await zeni.tap('Alex Martin');
      await zeni.tap('Alex Martin, for December');
      await zeni.tap('It is not a contribution');
      // The sheet tells it, and so does the page below.
      await zeni.see('It is not a contribution');
      await zeni.back();
      await zeni.see('€500.00 of €1,000.00');
      await zeni.see('Late: expected Dec 5');
    });
  });

  group('a part that did not come', () {
    /// December without the transfer of [name].
    FakeSupabase without(String name) {
      final server = FakeSupabase();
      forget(server, transferOf(server, name));
      return server;
    }

    testWidgets('waits on the home page of who owes it', (tester) async {
      final server = without('CAMILLE MOREAU');
      server.data.requests.clear();
      final zeni = await openHome(tester, server: server);
      await zeni.see('Your contribution has not arrived');
      await zeni.see('€500.00 expected Dec 5');

      // It comes at last: the bank tells it, and nobody has to.
      receive(server, 'VIR CAMILLE MOREAU', 50000, on: DateTime(2026, 12, 16));
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      zeni.dontSee('Your contribution has not arrived');
      await zeni.tap('Shared space');
      await zeni.tap('Contributions');
      await zeni.see('Arrived Dec 16');
    });

    testWidgets('is told apart when a part of it came', (tester) async {
      final server = without('CAMILLE MOREAU');
      receive(server, 'VIR CAMILLE MOREAU', 30000);
      final zeni = await openContributions(tester, server: server);
      await zeni.see('€800.00 of €1,000.00');
      await zeni.see('€200.00 missing, expected Dec 5');
    });

    testWidgets('of another is only told on the page', (tester) async {
      final zeni = await openHome(tester, server: without('ALEX MARTIN'));
      zeni.dontSee('Your contribution has not arrived');
      await zeni.tap('Shared space');
      await zeni.see('Late: Alex Martin');
    });

    testWidgets('sends an alert that opens the page', (tester) async {
      final server = without('CAMILLE MOREAU');
      server.data.notifications.insert(0, {
        'id': 'notification-contribution',
        'space_id': home,
        'kind': 'contribution_missing',
        'payload': <String, Object?>{
          'month': '2026-12-01',
          'due_on': '2026-12-05',
          'currency': 'EUR',
          'expected_cents': 50000,
          'received_cents': 0,
        },
        'read_at': null,
        'created_at': '2026-12-16T08:00:00Z',
      });
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.tapIcon('Activity, 4 new');
      await zeni.tap('Your contribution has not arrived');
      await zeni.see('Late: expected Dec 5');
      await zeni.see('Contributions');
    });

    testWidgets('can stay silent', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Alerts');
      await zeni.tap('My contribution has not arrived');
      expect(
        zeni.server.data.notificationSettings.single['contribution_reminders'],
        isFalse,
      );
    });
  });

  testWidgets('more than asked is told on top', (tester) async {
    final server = FakeSupabase();
    receive(server, 'VIR ALEX MARTIN VACANCES', 20000);
    final zeni = await openContributions(tester, server: server);
    await zeni.see('Arrived Dec 3 · €200.00 on top');
    await zeni.see('€1,000.00 of €1,000.00');
    // Two transfers: the list tells them apart.
    await zeni.tap('Alex Martin');
    await zeni.tap('Alex Martin Vacances');
    await zeni.see('Alex Martin, on top');
  });

  testWidgets('a transfer in another currency pays no part, and is told', (
    tester,
  ) async {
    final server = FakeSupabase()..data.addSwissContribution();
    forget(server, transferOf(server, 'ALEX MARTIN'));
    final zeni = await openContributions(tester, server: server);
    // Only what Camille paid: the part of Alex is still to come.
    await zeni.see('€500.00 of €1,000.00');
    await zeni.see(RegExp(r'· Not counted: CHF800\.00 in another currency$'));
    await zeni.tap('Alex Martin');
    await zeni.see('Alex Martin, not counted: in another currency');
  });

  testWidgets('what was paid stays paid when the group changes currency', (
    tester,
  ) async {
    final server = FakeSupabase();
    final zeni = await openHome(tester, server: server);
    await zeni.tap('Shared space');
    await zeni.tap('Main currency');
    await zeni.tap('CHF');
    await zeni.tap('Change the currency');
    server.answerAsAlex(accept: true);
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    zeni.dontSee('Automatic: EUR');
    await zeni.tap('Contributions');
    await zeni.see('€1,000.00 of €1,000.00');
    expect(server.data.contributionPlans.last['currency'], 'CHF');
  });

  group('an account kept by hand', () {
    FakeSupabase byHand() {
      final server = FakeSupabase();
      server.data.accounts.firstWhere(
        (row) => row['id'] == 'acc-joint',
      )['connection_id'] = null;
      return server;
    }

    testWidgets('asks, and does not check', (tester) async {
      final server = byHand();
      server.data.transactions
          .where((row) => row['account_id'] == 'acc-joint')
          .toList()
          .forEach((row) => forget(server, row));
      final zeni = await openHome(tester, server: server);
      await zeni.tap('Shared space');
      await zeni.see('€1,000.00 a month, on day 5');
      await zeni.tap('Contributions');
      await zeni.see(
        'Zeni does not read this account: it cannot tell who has already paid.',
      );
      expect(find.text('Expected Dec 5'), findsNWidgets(2));
    });

    testWidgets('still tells what was seen on it', (tester) async {
      final zeni = await openContributions(tester, server: byHand());
      await zeni.see('€1,000.00 of €1,000.00');
      expect(find.text('Arrived Dec 3'), findsNWidgets(2));
      zeni.dontSee(RegExp('^Zeni does not read this account'));
    });
  });

  testWidgets('without a network, everything is read and nothing asked', (
    tester,
  ) async {
    final zeni = await openContributions(tester);
    await zeni.loseNetwork();
    await zeni.see('Arrived Dec 3');
    await zeni.tapIcon('Change the split');
    zeni.dontSee('Who pays what?');
  });

  group('an income', () {
    Row profile(ZeniTester zeni) => zeni.server.data.profiles.single;

    Future<ZeniTester> openSettings(
      WidgetTester tester, {
      FakeSupabase? server,
    }) async {
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.tapIcon('Profile and settings');
      return zeni;
    }

    testWidgets('is given, hidden, then taken back', (tester) async {
      final zeni = await openSettings(tester);
      await zeni.see('Not given');
      await zeni.tap('Monthly income');
      await zeni.type('Monthly income', '2400');
      await zeni.tap('Save');
      await zeni.see('€2,400.00, visible to you only');
      expect(profile(zeni)['monthly_income_cents'], 240000);
      expect(profile(zeni)['income_visible'], isFalse);

      await zeni.tap('Monthly income');
      await zeni.tap('Show it to my groups');
      await zeni.tap('Save');
      await zeni.see('€2,400.00, visible to your groups');
      expect(profile(zeni)['income_visible'], isTrue);

      await zeni.tap('Monthly income');
      await zeni.tap('Remove it');
      await zeni.see('Not given');
      expect(profile(zeni)['monthly_income_cents'], isNull);
      expect(profile(zeni)['income_visible'], isFalse);
    });

    testWidgets('kept to oneself is asked for to divide by it', (tester) async {
      final server = FakeSupabase();
      server.data.profiles.single['monthly_income_cents'] = 240000;
      final zeni = await openContributions(tester, server: server);
      await zeni.tapIcon('Change the split');
      await zeni.tap('By income');
      // Already filled, and shown: only one touch is left.
      await zeni.see('Your monthly income');
      await zeni.tap('Save');
      await zeni.see('€600.00');
      await zeni.see('€400.00');
      expect(profile(zeni)['income_visible'], isTrue);
    });

    testWidgets('that changes moves nothing by itself', (tester) async {
      final server = FakeSupabase();
      server.data.profiles.single
        ..['monthly_income_cents'] = 240000
        ..['income_visible'] = true;
      server.data.contributionPlans.single
        ..['mode'] = 'income_ratio'
        ..['shares'] = <String, Object?>{me: 60000, alex: 40000};
      for (final (name, cents) in [
        ('CAMILLE MOREAU', 60000),
        ('ALEX MARTIN', 40000),
      ]) {
        transferOf(server, name)['amount_cents'] = cents;
      }
      final zeni = await openContributions(tester, server: server);
      await zeni.see('€1,000.00 of €1,000.00');
      zeni.dontSee('Divide again');

      server.data.members.firstWhere(
        (row) => row['space_id'] == home && row['user_id'] == alex,
      )['monthly_income_cents'] = 240000;
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      await zeni.see(
        'The incomes have changed: the parts no longer follow them.',
      );
      await zeni.tap('Divide again');
      expect(find.text('€500.00'), findsNWidgets(2));
    });

    testWidgets('is of no use alone', (tester) async {
      final server = FakeSupabase()
        ..data.forgetCamille()
        ..data.welcomeCamille();
      final zeni = await openSettings(tester, server: server);
      await zeni.see('Language');
      zeni.dontSee('Monthly income');
    });
  });
}
