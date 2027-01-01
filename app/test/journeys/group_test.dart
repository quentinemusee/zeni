import 'package:flutter_test/flutter_test.dart';

import '../support/demo_household.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Life in a group: its budget, who owes whom, and what everyone agrees on.
void main() {
  setUpAll(loadPhoneFonts);

  const home = DemoHousehold.homeSpace;
  final invitation = '/dev/invite?t=${DemoHousehold.invitationToken}';

  Future<ZeniTester> openGroup(
    WidgetTester tester, {
    FakeSupabase? server,
  }) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('Maison');
    return zeni;
  }

  /// The group's page, from its home screen.
  Future<ZeniTester> openGroupPage(
    WidgetTester tester, {
    FakeSupabase? server,
  }) async {
    final zeni = await openGroup(tester, server: server);
    await zeni.tap('Shared space');
    return zeni;
  }

  /// What the group limits [key] to this month, in cents.
  int? limitOf(ZeniTester zeni, String key) =>
      zeni.server.limitOf(home, DemoHousehold.category(home, key));

  /// An invitation to a group Camille is not in yet.
  FakeSupabase invited() {
    final server = FakeSupabase();
    server.data.invitations
      ..clear()
      ..add({
        'token': DemoHousehold.invitationToken,
        'space_id': 'space-trip',
        'name': 'Voyage',
      });
    return server;
  }

  testWidgets('two common accounts become one once everybody agrees', (
    tester,
  ) async {
    final server = FakeSupabase();
    // The joint account comes from the bank of Alex.
    server.data.accounts.firstWhere(
      (row) => row['id'] == DemoHousehold.joint,
    )['connection_id'] = DemoHousehold.partnerBank;
    bool stands() =>
        server.data.accounts.any((row) => row['id'] == DemoHousehold.checking);

    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('Maison');
    await zeni.tap('Shared space');
    final account = find.bySemanticsLabel(
      'Compte courant: account of the group',
    );
    await zeni.scrollTo(account);
    await zeni.tapOn(account);
    await zeni.see(
      'Is Compte courant the same account as one already in the group? '
      'Without an IBAN, Zeni cannot tell.',
    );
    await zeni.tapOn(find.text('Compte joint').last);
    await zeni.see('Sent to the other members for agreement');
    expect(stands(), isTrue);
    await zeni.scrollTo(
      find.text(
        'Join “Compte courant” with “Compte joint”: one account, for good',
      ),
    );

    server.answerAsAlex(accept: true);
    expect(stands(), isFalse);
  });

  group('what the others suggest', () {
    testWidgets('is accepted from the home screen', (tester) async {
      final zeni = await openGroup(tester);
      await zeni.see('Alex Martin suggests a change');
      await zeni.see('Budget Home maintenance: €80.00');
      expect(limitOf(zeni, 'home_maintenance'), isNull);

      await zeni.tapIcon('Accept');
      zeni.dontSee('Alex Martin suggests a change');
      expect(limitOf(zeni, 'home_maintenance'), 8000);
      await zeni.openTab('Budget');
      await zeni.see('Home maintenance');
    });

    testWidgets('is refused from the page of the group', (tester) async {
      final zeni = await openGroupPage(tester);
      await zeni.see('Waiting for agreement');
      await zeni.tapIcon('Refuse');
      zeni.dontSee('Waiting for agreement');
      await zeni.see(RegExp('Alex Martin · Refused'));
      expect(limitOf(zeni, 'home_maintenance'), isNull);
    });

    testWidgets('arrives while the app is open', (tester) async {
      final zeni = await openGroup(tester);
      await zeni.tapIcon('Accept');
      await zeni.see('You owe €53.53 to Alex Martin');

      // Alex pays the shopping, on another phone.
      zeni.server.data.settlements.clear();
      zeni.server.data.requests.add({
        ...zeni.server.data.requests.first,
        'id': 'request-split',
        'kind': 'expense_split',
        'payload': <String, Object?>{
          'split': <String, Object?>{
            DemoHousehold.me: 40,
            DemoHousehold.partner: 60,
          },
        },
        'status': 'pending',
        'space_request_votes': <Object?>[],
      });
      zeni.realtime.push();
      await zeni.wait(const Duration(seconds: 2));
      await zeni.see('Alex Martin suggests a change');
      await zeni.see('Default split: Camille Moreau: 40%, Alex Martin: 60%');
      await zeni.see('You owe €11.53 to Alex Martin');
    });
  });

  testWidgets('a change waits for the others, and can be withdrawn', (
    tester,
  ) async {
    final zeni = await openGroup(tester);
    await zeni.openTab('Budget');
    await zeni.tap('Groceries');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '350');
    await zeni.tap('Save');
    await zeni.see('Sent to the other members for agreement');
    expect(limitOf(zeni, 'groceries'), 30000);

    // It shows where it will apply, and where the day starts.
    await zeni.back();
    await zeni.see("Waiting for everyone's agreement");
    await zeni.see('Budget Groceries: €300.00 → €350.00');
    await zeni.openTab('Home');
    await zeni.tap('1 more');
    await zeni.see('Waiting for the other members');
    await zeni.tap('Waiting for the other members');
    await zeni.see('Budget Groceries: €300.00 → €350.00');
    await zeni.tap('Withdraw');
    zeni.dontSee('Withdraw');
    await zeni.see(RegExp('Camille Moreau · Withdrawn'));
    expect(limitOf(zeni, 'groceries'), 30000);
    await zeni.back();
    zeni.dontSee('Waiting for the other members');
    await zeni.openTab('Budget');
    // What Alex asked still waits there, for the user this time.
    zeni.dontSee('Budget Groceries: €300.00 → €350.00');
  });

  testWidgets('a trusted change applies at once', (tester) async {
    final server = FakeSupabase();
    server.data.members.firstWhere(
      (row) =>
          row['space_id'] == home && row['user_id'] == DemoHousehold.partner,
    )['trust_all'] = true;
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tap('Groceries');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '350');
    await zeni.tap('Save');
    zeni.dontSee('Sent to the other members for agreement');
    expect(limitOf(zeni, 'groceries'), 35000);
  });

  group('who owes whom', () {
    testWidgets('is settled from the home screen, and comes back', (
      tester,
    ) async {
      final zeni = await openGroup(tester);
      await zeni.see('You owe €53.53 to Alex Martin');
      await zeni.tap('Settle');
      await zeni.see('Record that you paid €53.53 to Alex Martin?');
      await zeni.tapOn(find.text('Settle').last);
      zeni.dontSee('You owe €53.53 to Alex Martin');

      await zeni.tap('Shared space');
      await zeni.see('All settled');
      await zeni.tap('Balance');
      await zeni.see('You paid €53.53 to Alex Martin');
      await zeni.see('Alex Martin paid you €42.00');
      // Recorded by mistake.
      await zeni.tapOn(find.byTooltip('Delete').first);
      await zeni.see('Delete this settlement? The debt it settled comes back.');
      await zeni.tap('Delete');
      await zeni.see('You owe €53.53 to Alex Martin');
    });

    testWidgets('may be paid by a transfer that only its owner is told of', (
      tester,
    ) async {
      final server = FakeSupabase()..data.debtPaidOn = '2026-12-10';
      final zeni = await openGroupPage(tester, server: server);
      await zeni.tap('Balance');
      await zeni.see('You owe €53.53 to Alex Martin');
      await zeni.see(
        RegExp('^On Dec 10, a transfer of this amount left your account'),
      );
      await zeni.tap('Settle');
      await zeni.tapOn(find.text('Settle').last);
      await zeni.see('You paid €53.53 to Alex Martin');
      zeni.dontSee(RegExp('a transfer of this amount'));
    });

    testWidgets('is still known from a server that looks for no transfer', (
      tester,
    ) async {
      final server = FakeSupabase()
        ..data.debtPaidOn = '2026-12-10'
        ..missing.add('settle_plan_payments');
      final zeni = await openGroupPage(tester, server: server);
      await zeni.tap('Balance');
      await zeni.see('You owe €53.53 to Alex Martin');
      zeni.dontSee(RegExp('a transfer of this amount'));
    });

    testWidgets('comes from expenses that open', (tester) async {
      final zeni = await openGroupPage(tester);
      await zeni.tap('Balance');
      await zeni.see('IKEA Lyon');
      await zeni.see(RegExp('Your part: €64.95'));
      await zeni.see(RegExp('Paid by Alex Martin'));
      await zeni.tapOn(find.text('Carrefour Market Lyon').first);
      await zeni.see('Shared with Maison');
      await zeni.see(RegExp('Paid by you'));
      await zeni.back();
      // The balance hides the tabs: its accounts open above it.
      await zeni.tap('IKEA Lyon');
      await zeni.tap('Account');
      await zeni.see('Its owner only shows the balance.');
      await zeni.back();
      await zeni.see('Shared expenses');
    });
  });

  group('an expense', () {
    Future<ZeniTester> openExpense(WidgetTester tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.openTab('Transactions');
      await zeni.type('Lidl, > 50 €, November…', 'edf');
      await zeni.tapOn(find.text('EDF Clients').first);
      return zeni;
    }

    testWidgets('is shared, then taken back', (tester) async {
      final zeni = await openExpense(tester);
      await zeni.see('Energy');
      await zeni.tap('Shared expense');
      await zeni.see(RegExp('visible to the members of Maison'));
      await zeni.tap('Share');
      await zeni.see('Shared with Maison');
      await zeni.see('Alex Martin');
      expect(zeni.server.data.sharedExpenses, hasLength(4));

      await zeni.tap('Stop sharing');
      await zeni.see(RegExp('^Take this expense back from the group?'));
      await zeni.tapOn(find.text('Stop sharing').last);
      zeni.dontSee('Shared with Maison');
      await zeni.see('Energy');
      expect(zeni.server.data.sharedExpenses, hasLength(3));
    });

    testWidgets('is shared in part, each member with their own', (
      tester,
    ) async {
      final zeni = await openExpense(tester);
      await zeni.tap('Shared expense');
      await zeni.type('Shared amount', '1000');
      await zeni.tap('Share');
      await zeni.see("Between 0 and the transaction's amount");

      await zeni.type('Shared amount', '30');
      await zeni.tap('Amounts per member');
      await zeni.type('Camille Moreau (you)', '10');
      await zeni.type('Alex Martin', '10');
      await zeni.tap('Share');
      await zeni.see('The parts must add up to -€30.00.');
      await zeni.type('Alex Martin', '20');
      await zeni.tap('Share');
      await zeni.see('Shared with Maison');
      await zeni.see('Paid by you · -€30.00');
      await zeni.see('-€20.00');
      expect(zeni.server.data.sharedExpenses.last['amount_cents'], -3000);
    });
  });

  testWidgets('without a group, sharing an expense starts one', (tester) async {
    final server = FakeSupabase();
    server.data
      ..spaces.removeWhere((row) => row['id'] == home)
      ..members.removeWhere((row) => row['space_id'] == home)
      ..accounts.removeWhere((row) => row['owner_space_id'] == home)
      ..sharedExpenses.clear()
      ..settlements.clear()
      ..requests.clear();
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'edf');
    await zeni.tapOn(find.text('EDF Clients').first);
    await zeni.tap('Shared expense');
    await zeni.see(RegExp('^Create or join a'));
    await zeni.tap('Add a shared space');
    await zeni.tap('Create a shared space');
    await zeni.type('Name of the shared space', 'Colocation');
    await zeni.tap('Save');
    await zeni.see('Invite');
  });

  group('the group itself', () {
    testWidgets('is created, named and invites', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tapIcon('Add a shared space');
      await zeni.tap('Create a shared space');
      await zeni.type('Name of the shared space', 'Colocation');
      await zeni.tap('Save');

      // Its page: the first thing to do is to invite.
      await zeni.see('Colocation');
      await zeni.see('Camille Moreau (you)');
      await zeni.tap('Invite');
      await zeni.see('Anyone with this link or QR code can join for 7 days.');
      await zeni.tap('Copy the link');
      await zeni.see('Link copied');
      // Away from what the other apps of the phone read.
      expect(zeni.links.copied.single, endsWith(invitation));
      await zeni.tap('Share');
      expect(zeni.links.shared, zeni.links.copied);

      await zeni.back();
      await zeni.tapIcon('Rename');
      await zeni.type('Name of the shared space', 'La coloc');
      await zeni.tap('Save');
      await zeni.see('La coloc');
      await zeni.back();
      await zeni.see('La coloc');
    });

    testWidgets('shows what each member chose to show', (tester) async {
      final zeni = await openGroupPage(tester);
      await zeni.see('Accounts of the group');
      await zeni.see('Imported by 2 members');
      await zeni.tap('Livret A');
      await zeni.see('Shown in Maison');
      await zeni.tap('Everything');
      await zeni.see('Personal, shown here: Everything');
      expect(zeni.server.data.visibilities.last, {
        'account_id': DemoHousehold.livret,
        'space_id': home,
        'level': 'full',
      });
    });

    testWidgets('adds up what its members show', (tester) async {
      final zeni = await openGroup(tester);
      await zeni.openTab('Accounts');
      // The joint account, and one that each member shows.
      await zeni.see('€1,187.34');
      await zeni.see('€412.18');
      await zeni.see('€934.50');
      await zeni.see('€2,534.02');
    });

    testWidgets('has rules everyone agrees on', (tester) async {
      final zeni = await openGroupPage(tester);
      await zeni.tap('Default split of shared expenses');
      await zeni.tap('Percentages');
      await zeni.type('Camille Moreau (you)', '70');
      await zeni.type('Alex Martin', '70');
      await zeni.tap('Save');
      await zeni.see('Whole percentages adding up to 100');
      await zeni.type('Alex Martin', '30');
      await zeni.tap('Save');
      await zeni.see('Sent to the other members for agreement');
      await zeni.see('Default split: Camille Moreau: 70%, Alex Martin: 30%');

      // Trusting the others is one's own decision.
      await zeni.tap('Trust all changes');
      expect(
        zeni.server.data.members.firstWhere(
          (row) =>
              row['space_id'] == home && row['user_id'] == DemoHousehold.me,
        )['trust_all'],
        isTrue,
      );
    });

    testWidgets('is left behind in one place', (tester) async {
      final zeni = await openGroupPage(tester);
      await zeni.tap('Leave the space');
      await zeni.see(
        'Leave Maison? Your accounts stop being visible there at once.',
      );
      await zeni.tapOn(find.text('Leave the space').last);

      // Back home, in the personal space.
      await zeni.see('Hello Camille');
      await zeni.see('€1,438.40 spent of €1,900');
      zeni.dontSee('Maison');
      await zeni.see('Add a shared space');
    });
  });

  group('an invitation', () {
    testWidgets('is followed even before signing in', (tester) async {
      final zeni = await ZeniTester.start(
        tester,
        server: invited(),
        signedIn: false,
      );
      await zeni.openLink(invitation);
      await zeni.tap('Continue with Google');
      await zeni.see('Alex Martin invites you to Voyage (2 members).');
      await zeni.tap('Join');
      await zeni.see('Hello Camille');
      await zeni.see('Voyage');
      await zeni.see('Shared space');
      expect(
        zeni.server.data.members.where(
          (row) =>
              row['space_id'] == 'space-trip' &&
              row['user_id'] == DemoHousehold.me,
        ),
        hasLength(1),
      );
    });

    testWidgets('is opened above any page, and can be declined', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester, server: invited());
      await zeni.tapIcon('Profile and settings');
      await zeni.openLink(invitation);
      await zeni.see('Alex Martin invites you to Voyage (2 members).');
      await zeni.tapIcon('Close');
      await zeni.see('Hello Camille');
      zeni.dontSee('Voyage');
    });

    testWidgets('is pasted, whatever is around the link', (tester) async {
      final zeni = await ZeniTester.start(tester);
      Future<void> paste(String text) async {
        await zeni.tapIcon('Add a shared space');
        await zeni.tap('Join with a link');
        await zeni.type('Invitation link', text);
        await zeni.tap('Open');
      }

      await paste('see you there!');
      await zeni.see('This invitation is unknown or expired.');
      await paste('Join me: https://zeni.test$invitation :)');
      await zeni.see('You are already a member of Maison.');
      await zeni.tap('Open');
      await zeni.see('Shared space');
    });

    testWidgets('that nobody sent leads nowhere', (tester) async {
      final server = FakeSupabase();
      server.data.invitations.clear();
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.openLink(invitation);
      await zeni.see('This invitation is unknown or expired.');
      await zeni.see('Ask a member of the group for a new link.');
    });

    testWidgets('is still good after a network failure', (tester) async {
      final zeni = await ZeniTester.start(tester, server: invited());
      zeni.server.offline = true;
      await zeni.openLink(invitation);
      await zeni.see('No connection. Check your network and try again.');
      zeni.dontSee('This invitation is unknown or expired.');

      zeni.server.offline = false;
      await zeni.tap('Retry');
      await zeni.see('Alex Martin invites you to Voyage (2 members).');
    });
  });
}
