import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart' show FakePostgrestError;
import '../support/zeni_tester.dart';

/// Leaving Zeni for good.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Delete my account');
    return zeni;
  }

  Future<void> confirm(ZeniTester zeni, {String word = 'delete'}) async {
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Delete my account'));
    await zeni.type('Type DELETE to confirm', word);
    await zeni.tap('Delete');
  }

  testWidgets('says what goes, with the figures of the user', (tester) async {
    final zeni = await open(tester);
    await zeni.see('Banque des Alpes, Néo Banque');
    await zeni.see(
      'Zeni loses its access. Your accounts at the bank do not change.',
    );
    final transactions = zeni.server.data.transactions.where(
      (row) => const {
        DemoHousehold.checking,
        DemoHousehold.card,
        DemoHousehold.online,
        DemoHousehold.livret,
        DemoHousehold.pea,
      }.contains(row['account_id']),
    );
    await zeni.see('5 accounts and ${transactions.length} transactions');
    await zeni.see('You leave Maison');
    await zeni.see(RegExp('You owe €53.53 to Alex Martin'));
    await zeni.see(RegExp('Zeni will consider this settled'));
  });

  testWidgets('deletes everything, then starts from scratch', (tester) async {
    final zeni = await open(tester);
    await confirm(zeni);
    await zeni.see('Your account has been deleted.');
    await zeni.see('Continue with Google');
    // Asked by the user: no session « has expired ».
    zeni.dontSee(RegExp('expired'));
    expect(zeni.server.data.transactions, isEmpty);

    // Nothing is left on the phone either.
    await zeni.loseNetwork();
    await zeni.relaunch();
    await zeni.see('Continue with Google');

    await zeni.findNetwork();
    await zeni.tap('Continue with Google');
    await zeni.see('Welcome to Zeni');
    zeni.dontSee('Maison');
  });

  testWidgets('asks for the right word', (tester) async {
    final zeni = await open(tester);
    await confirm(zeni, word: 'yes');
    expect(find.text('Type DELETE to confirm'), findsNWidgets(2));
    await zeni.tap('Cancel');
    expect(zeni.server.calls, isNot(contains('delete-account')));
    await zeni.see('You leave Maison');
  });

  testWidgets('cannot be left while it runs', (tester) async {
    final zeni = await open(tester);
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Delete my account'));
    await zeni.type('Type DELETE to confirm', 'DELETE');
    zeni.server.latency = const Duration(seconds: 5);
    // Without waiting for the end, unlike the rest.
    Future<void> moment() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.text('Delete'));
    await moment();
    expect(find.text('Deleting your account…'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await moment();
    expect(find.text('Deleting your account…'), findsOneWidget);
    // The session closes, and the server is told.
    await zeni.settle();
    await zeni.wait(const Duration(seconds: 6));
    await zeni.see('Your account has been deleted.');
  });

  testWidgets('tells when it fails, and can be asked again', (tester) async {
    final zeni = await open(tester);
    zeni.server.failures['delete-account'] = const FakePostgrestError(
      'unavailable',
      '',
      status: 500,
    );
    await confirm(zeni);
    await zeni.see('Something went wrong. Please try again.');
    await zeni.see('You leave Maison');
    zeni.server.failures.clear();
    await confirm(zeni);
    await zeni.see('Your account has been deleted.');
  });

  testWidgets('a lost answer is not a failure for ever', (tester) async {
    final zeni = await open(tester);
    zeni.server.lostAnswers.add('delete-account');
    await confirm(zeni);
    await zeni.see('No connection. Check your network and try again.');
    // It was done: the server no longer knows the user who asks again.
    zeni.server.lostAnswers.clear();
    await confirm(zeni);
    await zeni.see('Your account has been deleted.');
    await zeni.see('Continue with Google');
  });

  testWidgets('a session that ended cannot delete anything', (tester) async {
    final zeni = await open(tester);
    zeni.server.knowsSession = false;
    await confirm(zeni);
    await zeni.see('Your session has expired. Please sign in again.');
    expect(zeni.server.data.transactions, isNotEmpty);
  });
}
