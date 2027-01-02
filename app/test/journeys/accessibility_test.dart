import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/pushes.dart';

import '../support/bank_files.dart';
import '../support/contrast.dart';
import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/reach.dart';
import '../support/zeni_tester.dart';

/// The app for who sees, touches or reads differently.
void main() {
  setUpAll(loadPhoneFonts);

  /// Opens every main screen in turn, and checks each.
  Future<void> visitScreens(ZeniTester zeni, Check check) async {
    await check('home');
    await zeni.tap('Available');
    await check('available');
    await zeni.back();
    await zeni.tap('8 transactions to sort');
    await check('quick sort');
    await zeni.back();
    await zeni.openTab('Accounts');
    await check('accounts');
    await zeni.tap('Compte courant');
    await check('account');
    await zeni.tapIcon('Account options');
    await check('account options');
    await zeni.back();
    await zeni.openTab('Transactions');
    await check('transactions');
    await zeni.tap('Coming up');
    await check('upcoming payments');
    await zeni.tap(RegExp('guessed by Zeni'));
    await check('guessed payment');
    await zeni.tap('Stop expecting it');
    await zeni.tap('Dismissed payments');
    await check('dismissed payments');
    await zeni.tap('Put back');
    await zeni.tap('Coming up');
    await zeni.tap('Lidl Villeurbanne');
    await check('transaction');
    await zeni.tap('Split');
    await check('split');
    await zeni.back();
    await zeni.openTab('Budget');
    await check('budgets');
    await zeni.tap('Spending by category');
    await check('spending by category');
    await zeni.back();
    await zeni.tap(RegExp('^A month costs you'));
    await check('months');
    await zeni.tap('Income');
    await check('months of income');
    await zeni.back();
    await zeni.tap('Transport');
    await check('budget');
    await zeni.tap('Alerts');
    await check('alerts of a budget');
    await zeni.back();
    await zeni.tapIcon('Edit the budget');
    await check('limit');
    await zeni.back();
    await zeni.back();
    await zeni.tap('See all');
    await check('yearly expenses');
    await zeni.back();
    await zeni.openTab('Home');
    await zeni.tapIcon('Activity, 3 new');
    await check('activity');
    await zeni.tapIcon('Choose my alerts');
    await check('alerts');
    await zeni.see('Discreet notifications');
    await check('end of the alerts');
    await zeni.back();
    await zeni.back();
    await zeni.tapIcon('Profile and settings');
    await check('settings');
    await zeni.back();
    await zeni.tap('Maison');
    await check('group home');
    await zeni.tap('Shared space');
    await check('group');
    await zeni.tap('Balance');
    await check('balance');
    zeni.server.data.debtPaidOn = '2026-12-10';
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see(RegExp('a transfer of this amount'));
    await check('debt a transfer may have paid');
  }

  /// Opens the sheets, the dialogs and the forms, and checks each.
  Future<void> visitForms(ZeniTester zeni, Check check) async {
    await zeni.tapIcon('Add a shared space');
    await check('add a space');
    await zeni.tap('Create a shared space');
    await check('name of a space');
    await zeni.tap('Cancel');

    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    await check('add an account');
    await zeni.tap('Manual account');
    await check('manual account');
    await zeni.back();
    await zeni.tapIcon('Add');
    await zeni.tap('Link a bank');
    await check('banks');
    await zeni.back();
    await zeni.tap('Compte courant');
    await zeni.tapIcon('Account options');
    await zeni.tap('Change type');
    await check('type of an account');
    await zeni.back();
    await zeni.tapIcon('Account options');
    await zeni.tap('Remove this bank');
    await check('confirmation');
    await zeni.tap('Cancel');

    await zeni.openTab('Transactions');
    await zeni.tap('All accounts');
    await check('accounts shown');
    await zeni.back();
    await zeni.tap('Lidl Villeurbanne');
    await zeni.tap('Shared expense');
    await check('share an expense');
    await zeni.tap('Amounts per member');
    await check('amounts per member');
    await zeni.back();
    await zeni.tap('Lidl Villeurbanne');
    await zeni.tap('Category');
    await check('category picker');
    await zeni.type('Find or create a category', 'gar');
    await check('category search');
    await zeni.tap('Create “gar”');
    await check('new category');
    await zeni.tap('Main category');
    await check('place of a category');
    await zeni.back();
    await zeni.tap('Icon');
    await check('icons of a category');
    await zeni.back();
    await zeni.tapOn(find.bySemanticsLabel('Another color'));
    await check('exact color of a category');
    await zeni.back();
    await zeni.tap('Save');
    await check('identical transactions');
    await zeni.tap('This one only');
    await zeni.back();
    await zeni.tapIcon('Show menu');
    await check('menu');
    await zeni.tap('Categories');
    await zeni.tap('Housing');
    await check('categories');
    await zeni.tap('Energy');
    await check('category');
    await zeni.back();
    await zeni.back();
    await zeni.tapIcon('Show menu');
    await zeni.tap('Rules');
    await check('rules');
    await zeni.tap('New rule');
    await check('new rule');
    await zeni.tap('Cancel');
    await zeni.back();

    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await check('add a goal');
    await zeni.tap('Save every month');
    await check('monthly savings');
    await zeni.back();
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Prepare a project');
    await check('project');
    await zeni.back();
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Anticipate a yearly expense');
    await check('yearly expense');
    await zeni.tap('Choose a past payment (optional)');
    await check('past payments');
    await zeni.back();
    await zeni.back();

    await zeni.openTab('Home');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Camille Moreau');
    await check('name');
    await zeni.tap('Cancel');
    await zeni.tap('Language');
    await check('language');
    await zeni.back();
    await zeni.tap('Budget month starts on');
    await check('first day of the month');
    await zeni.back();
    await zeni.tap('Delete my account');
    await check('what is deleted');
    await zeni.tapOn(find.byType(FilledButton));
    await check('last question');
    await zeni.tap('Cancel');
    await zeni.back();
    await zeni.tap('Alerts');
    await zeni.tap('Other…');
    await zeni.type('Percentage of the budget', '0');
    await zeni.tap('Save');
    await check('another threshold');
    await zeni.tap('Cancel');
    await zeni.back();
    await zeni.back();
    await zeni.tap('Maison');
    await zeni.tap('Shared space');
    await zeni.tap('Invite');
    await check('invite');
    await zeni.back();
    await zeni.tap('Compte en ligne');
    await check('what the others see');
    await zeni.back();
    await zeni.tap('Personal expenses marked as common');
    await check('common expenses');
    await zeni.back();
    await zeni.tap('Default split of shared expenses');
    await zeni.tap('Percentages');
    await check('default split');
    await zeni.tap('Cancel');
    await zeni.back();
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Show menu');
    await zeni.tap('Categories');
    await zeni.tap('Jardin');
    await check('shared categories');
    await zeni.tap('Edit');
    await zeni.see('Add to my categories');
    await check('shared category');
    await zeni.tap('Add to my categories');
    await zeni.see('In your categories');
    await check('copied category');
    await zeni.back();
    await zeni.openLink('/dev/invite?t=${DemoHousehold.invitationToken}');
    await check('invitation');
  }

  /// Divides what a joint account needs, and checks each step.
  Future<void> visitContributions(ZeniTester zeni, Check check) async {
    await zeni.tap('Maison');
    await zeni.tap('Compte joint');
    await check('joint account');
    await zeni.tap('Contributions');
    await check('contributions');
    await zeni.tap('Alex Martin');
    await zeni.see('Contribution');
    await check('transfer to the joint account');
    await zeni.tap('Alex Martin, for December');
    await check('who sent a transfer');
    await zeni.back();
    await zeni.back();
    await zeni.tap('November');
    await check('contributions of another month');
    await zeni.tapIcon('Change the split');
    await check('split of the contributions');
    await zeni.tap('By income');
    await check('income');
    await zeni.tap('From your accounts: €2,450.00');
    await zeni.tap('Save');
    await check('split by income');
    await zeni.tap('Alex Martin');
    await zeni.type('Part of each month', '2000');
    await zeni.tap('Apply');
    await check('part of a member');
    await zeni.tap('Cancel');
    await zeni.tap('Transfers expected');
    await check('day of the transfers');
    await zeni.back();
    await zeni.tapIcon('Stop asking for contributions');
    await check('end of the contributions');
    await zeni.tap('Cancel');
    await zeni.tap('Propose to the group');
    await check('proposal that waits');

    // A transfer without a name, and one that did not come.
    final data = zeni.server.data..contributions.clear();
    data.transactions
      ..removeWhere(
        (row) =>
            row['raw_label'] == 'VIR CAMILLE MOREAU' &&
            row['booked_at'] == '2026-12-03',
      )
      ..lastWhere((row) => row['raw_label'] == 'VIR ALEX MARTIN').addAll({
        'raw_label': 'VIR INSTANTANE',
        'normalized_label': 'VIR INSTANTANE',
        'counterparty': null,
        'version': 2,
      });
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see('Who sent this transfer?');
    await check('late contributions');
    await zeni.back();
    await zeni.back();
    await zeni.see('Your contribution has not arrived');
    await check('home with a late contribution');
    await zeni.tap('Shared space');
    await zeni.tap('Contributions');
    data
      ..contributionPlans.clear()
      ..requests.clear();
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see('Propose a split');
    await check('first contributions');
  }

  /// Goes back to a month that is over, and checks how it went.
  Future<void> visitMonthOver(ZeniTester zeni, Check check) async {
    zeni.server.data
      ..addTransaction(
        'washing-machine',
        DemoHousehold.checking,
        DateTime(2026, 11, 19),
        'CB DARTY LYON',
        -64900,
        'electronics',
      )
      ..addTransaction(
        'market',
        DemoHousehold.checking,
        DateTime(2026, 11, 20),
        'CB SUMUP MARCHE ST ANTOINE',
        -1250,
        'uncategorized',
      );
    await zeni.relaunch();
    await zeni.openTab('Budget');
    await zeni.tapIcon('Previous month');
    await zeni.see(RegExp('^You kept'));
    await check('month over');
    await zeni.see('Average of the 3 months before');
    await check('what changed');
    await zeni.see('Unusual expenses');
    await check('unusual expenses');
    await zeni.tap('Holidays');
    await check('category without a limit');
    await zeni.tap('Set a limit');
    await check('limit of this category');
    await zeni.back();
    await zeni.back();
    await zeni.tap('Sort them for a truer picture');
    await check('quick sort of a month');
  }

  /// Loses the network, and checks what tells it.
  Future<void> visitOffline(ZeniTester zeni, Check check) async {
    await zeni.loseNetwork();
    await check('home without a network');
    await zeni.tapIcon('Add a shared space');
    await check('refusal of a change');
    await zeni.tap('Close');

    // A button that keeps the focus of a keyboard while its tab goes away is
    // told as out of reach when the tab is back, though it is not: the home
    // is looked at again below.
    FocusManager.instance.primaryFocus?.unfocus();

    // What the phone keeps for later.
    await zeni.openTab('Transactions');
    await zeni.tap('Decathlon Bron');
    await zeni.tap('Category');
    await zeni.tap('Sport');
    await check('transaction not saved yet');
    await zeni.back();
    await check('transactions with a change kept');
    // The message leaves: with the largest texts it hides the accounts.
    await zeni.wait(const Duration(seconds: 11));
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await zeni.tap('Update the balance');
    await check('balance without a network');
    await zeni.type('Balance', '5000');
    await zeni.tap('Save');
    await zeni.back();
    await check('accounts with a balance kept');
    await zeni.wait(const Duration(seconds: 11));
    await zeni.tap(RegExp('changes kept on this phone'));
    await check('changes kept');
    await zeni.back();
    await zeni.openTab('Home');
    await check('home with changes kept');
    await zeni.tap('Without your latest changes');
    await check('figures without the changes');
    await zeni.tap('Close');
    FocusManager.instance.primaryFocus?.unfocus();
    await zeni.tapIcon('Profile and settings');
    await check('settings without a network');
    await zeni.tap('Sign out');
    await check('sign-out with changes kept');
    await zeni.tap('Stay signed in');

    // What comes back: someone chose meanwhile.
    final server = zeni.server;
    server.functions['set_transaction_category']!.run({
      'p_transaction_id': server.data.transactions.firstWhere(
        (row) => '${row['raw_label']}'.contains('DECATHLON'),
      )['id'],
      'p_category_id': DemoHousehold.category(DemoHousehold.meSpace, 'gifts'),
      'p_learn': false,
      'p_apply_to_past': false,
    });
    server.data.accounts.firstWhere(
      (row) => row['name'] == 'PEA',
    )['balance_cents'] = 600000;
    await zeni.back();
    await zeni.findNetwork();
    await zeni.see(RegExp('was put in Gifts meanwhile'));
    await check('changes that came back');
  }

  /// Shares an expense and settles a debt without the network, and checks
  /// what shows it, then what comes back.
  Future<void> visitLateExpenses(ZeniTester zeni, Check check) async {
    await zeni.loseNetwork();
    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'edf');
    await zeni.see('EDF Clients');
    await zeni.tapOn(find.text('EDF Clients').first);
    await zeni.tap('Shared expense');
    await zeni.tap('Share');
    await zeni.wait(const Duration(seconds: 11));
    await check('shared expense not saved yet');
    await zeni.back();
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.tap('Settle');
    await zeni.tapOn(find.text('Settle').last);
    await zeni.wait(const Duration(seconds: 11));
    await check('debt with a repayment kept');
    await zeni.tap('Shared space');
    await zeni.tap('Balance');
    await check('repayment not saved yet');
    await zeni.back();
    await zeni.back();
    FocusManager.instance.primaryFocus?.unfocus();

    final data = zeni.server.data;
    data
      ..shareExpense(
        data.transactions.lastWhere(
          (row) => '${row['raw_label']}'.contains('EDF'),
        ),
        DemoHousehold.homeSpace,
        DemoHousehold.me,
        part: -1000,
      )
      ..settlements.add({
        ...data.settlements.first,
        'id': 'settlement-2',
        'from_user': DemoHousehold.me,
        'to_user': DemoHousehold.partner,
        'amount_cents': 5353,
      });
    await zeni.findNetwork();
    await zeni.see(RegExp('^Not counted'));
    await check('expenses that came back');
  }

  /// Locks the app, and checks what hides it.
  Future<void> visitLock(ZeniTester zeni, Check check) async {
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.relaunch(locks: true);
    await zeni.see('Your accounts are locked');
    await check('lock');
  }

  /// Turns the notifications of the phone off, and checks what offers them.
  Future<void> visitSilence(ZeniTester zeni, Check check) async {
    zeni.pushes.current = PushStatus.off;
    await zeni.relaunch();
    await zeni.see('Never miss a thing');
    await check('offer of the alerts');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Alerts');
    await zeni.see('Your phone does not show these alerts');
    await check('alerts that do not show');
  }

  /// Puts the widget on the home screen of a phone that locks the app, and
  /// checks what offers to show the amounts there.
  Future<void> visitHomeWidget(ZeniTester zeni, Check check) async {
    await zeni.relaunch(locks: true);
    zeni.homeWidget.place();
    await zeni.updateWidget();
    await zeni.see('Show your amounts on the widget?');
    await check('offer of the amounts on the widget');
    await zeni.tap('Show');
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Amounts on the widget');
    await check('settings of the widget');
  }

  /// Lets something go wrong, and checks what asks to tell it.
  Future<void> visitCrash(ZeniTester zeni, Check check) async {
    zeni.crashReports.crash();
    await zeni.relaunch();
    await zeni.see('Zeni ran into a problem');
    await check('question about the crash reports');
    await zeni.tap('Send');
    await check('thanks for the crash reports');
  }

  /// Brings files into an account, takes them back, and saves some.
  Future<void> visitFiles(ZeniTester zeni, Check check) async {
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await check('account kept by hand');
    await zeni.tap('Import a file');
    await check('how to get a file');
    zeni.documents.put('statement.pdf', '%PDF-1.7');
    await zeni.tap('Choose a file');
    await check('useless file');
    zeni.documents.put(
      'numbers.csv',
      'Date;What;Price;Count\n14/12/2026;Cinema;24;2\n',
    );
    await zeni.tap('Choose another file');
    await check('unclear file');
    await zeni.tap('Price');
    await check('money in only');
    zeni.documents.open('export.csv', bankFiles['BoursoBank']!);
    await zeni.settle();
    await check('account of a file');
    await zeni.tap('PEA');
    await check('import');
    await zeni.tap('export.csv');
    await check('columns');
    await zeni.tap('Amount');
    await check('column of the amounts');
    await zeni.back();
    await zeni.back();
    await zeni.tap('Balance after the import');
    await check('balance');
    await zeni.tap('Another amount');
    await check('typed balance');
    await zeni.tap('Cancel');
    await zeni.tap('Add 4 transactions');
    await check('imported');
    await zeni.tapIcon('Account options');
    await zeni.see('Remove the file imported on Dec 16, 2026');
    await check('options after an import');
    await zeni.tap('Remove the file imported on Dec 16, 2026');
    await check('confirmation');
    await zeni.tap('Remove');
    await check('removed');

    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'carrefour');
    await zeni.tapIcon('Show menu');
    await check('menu of a search');
    await zeni.tap(RegExp('^Export these'));
    await check('saved');
  }

  /// A file comes in while the server does not tell what it knows of imports.
  Future<void> visitFileUnprepared(ZeniTester zeni, Check check) async {
    zeni.documents.open('export.csv', bankFiles['BoursoBank']!);
    await zeni.settle();
    await zeni.see('Zeni could not prepare the import');
    await check('import not prepared');
  }

  /// Signs in with an address, and checks each step until the new password.
  Future<void> visitEmailSignIn(ZeniTester zeni, Check check) async {
    const address = 'camille@example.org';
    await check('sign in');
    await zeni.tap('Continue with email');
    await check('sign in with an address');
    await zeni.type('Email address', address);
    await zeni.type('Password', 'not this one');
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Sign in'));
    await zeni.see('Wrong address or password.');
    await check('wrong password');
    await zeni.tap('Create an account');
    await check('create an account');
    await zeni.tap('Create my account');
    await zeni.see('Enter your name.');
    await check('what an account needs');
    await zeni.type('Your name', 'Camille');
    await zeni.type('Email address', 'new@example.org');
    await zeni.tap('Create my account');
    await zeni.see('Check your inbox');
    await check('link to confirm the address');
    await zeni.type('Code of the mail', '000000');
    await zeni.tap('Continue');
    await zeni.see(RegExp('^This code is not the right one'));
    await check('code that is refused');
    await zeni.openLink(zeni.server.mails.last.appLink);
    await check('password of a new account');
    await zeni.tapOn(find.byType(CloseButton));
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Sign out');
    await zeni.tap('Continue with email');
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', address);
    await check('forgotten password');
    await zeni.tap('Send the link');
    await check('link to a new password');
    await zeni.openLink('/dev/auth/reset?code=too-old');
    await check('link that no longer works');
    zeni.server.failures['token'] = const FakePostgrestError(
      'over_request_rate_limit',
      'Slow down',
      status: 429,
    );
    await zeni.openLink('/dev/auth/reset?code=too-soon');
    await check('link to try again');
    zeni.server.failures.clear();
    await zeni.openLink(zeni.server.mails.last.appLink);
    await check('new password');
    await zeni.type('New password', 'a brand new password');
    await zeni.tap('Save');
    await zeni.see('Hello Camille');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Change password');
    await check('change the password');
    await zeni.openLink('/dev/auth/reset?code=too-old');
    await zeni.see('You are already signed in.');
    await check('link while signed in');
  }

  // The visits that start without a session.
  const signedOut = {'page of the sign-in'};

  // The servers that are not the usual one.
  final servers = {
    'page of the sign-in': () => FakeSupabase()
      ..emailAccounts['camille@example.org'] = FakeEmailAccount(
        password: 'correct horse battery',
      ),
    'page of a file without a server': () => FakeSupabase()
      ..failures['account_imports'] = const FakePostgrestError('XX000', 'down'),
    'page in two currencies': () => FakeSupabase()
      ..data.addSwissAccount()
      ..data.addSwissContribution(),
  };

  /// Looks at what two currencies add to the screens.
  Future<void> visitCurrencies(ZeniTester zeni, Check check) async {
    await check('home in two currencies');
    await zeni.tap('Available');
    await zeni.see(RegExp('^Not counted'));
    await check('available in two currencies');
    await zeni.back();
    await zeni.openTab('Accounts');
    await check('net worth in two currencies');
    await zeni.tap('Total in EUR');
    await check('converted net worth');
    await zeni.openTab('Transactions');
    await zeni.see(RegExp('^Bars in EUR'));
    await check('transactions in two currencies');
    await zeni.openTab('Budget');
    await zeni.see(RegExp('^Not counted'));
    await check('budgets in two currencies');
    await zeni.tapIcon('Previous month');
    await zeni.see('CHF');
    await check('month over in two currencies');
    await zeni.tap(RegExp('^A month costs you'));
    await zeni.tap('CHF');
    await check('months in another currency');
    await zeni.back();
    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    await zeni.tap('Manual account');
    await zeni.tap('EUR');
    await check('currency of an account');
    await zeni.tap('CHF');
    await zeni.back();
    await zeni.openTab('Home');
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Main currency');
    await check('settings with a main currency');
    await zeni.tap('Main currency');
    await check('choice of the main currency');
    await zeni.tap('CHF');
    await check('warning before another main currency');
    await zeni.tap('Change the currency');
    await check('settings with a chosen currency');
    await zeni.back();
    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Anticipate a yearly expense');
    await zeni.tap('Choose a past payment (optional)');
    await zeni.see(RegExp('^Only payments in CHF'));
    await check('past payments in one currency');
    await zeni.back();
    await zeni.back();
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.tap('Shared space');
    await zeni.tap('Contributions');
    await zeni.see(RegExp('Not counted'));
    await check('contribution in another currency');
  }

  final visits = {
    'screen': visitScreens,
    'page in two currencies': visitCurrencies,
    'form': visitForms,
    'page of the contributions': visitContributions,
    'page of the files': visitFiles,
    'page of a file without a server': visitFileUnprepared,
    'page of a month that is over': visitMonthOver,
    'offline page': visitOffline,
    'page with expenses kept': visitLateExpenses,
    'locked page': visitLock,
    'page of a silent phone': visitSilence,
    'page with a widget': visitHomeWidget,
    'page after a crash': visitCrash,
    'page of the sign-in': visitEmailSignIn,
  };
  for (final MapEntry(key: kind, value: visit) in visits.entries) {
    for (final brightness in Brightness.values) {
      testWidgets('every $kind can be read and touched (${brightness.name})', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final zeni = await ZeniTester.start(
          tester,
          server: servers[kind]?.call(),
          signedIn: !signedOut.contains(kind),
          brightness: brightness,
        );
        final problems = <String>[];
        await visit(zeni, (screen) async {
          for (final guideline in [
            androidTapTargetGuideline,
            labeledTapTargetGuideline,
          ]) {
            final result = await guideline.evaluate(tester);
            if (!result.passed) problems.add('$screen: ${result.reason}');
          }
          for (final text in [
            ...await hardToRead(tester),
            ...await outOfKeyboardReach(tester),
          ]) {
            problems.add('$screen: $text');
          }
        });
        semantics.dispose();
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }

    testWidgets('every $kind fits a small phone with the largest texts', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(
        tester,
        server: servers[kind]?.call(),
        signedIn: !signedOut.contains(kind),
        phone: Phone.small,
        textScale: 2,
        // Three buttons take more room than a gesture does.
        navigationBar: 48,
      );
      final problems = <String>[];
      await visit(zeni, (screen) async {
        expect(tester.takeException(), isNull, reason: 'on the screen $screen');
        for (final text in await outOfReach(tester)) {
          problems.add('$screen: $text');
        }
      });
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}

/// Looks at what the [screen] shows.
typedef Check = Future<void> Function(String screen);
