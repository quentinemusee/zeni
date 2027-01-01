import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart' show FakePostgrestError;
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

const _address = 'camille@example.org';
const _password = 'correct horse battery';
const _wrong = 'Wrong address or password.';
const _expired = 'This link no longer works.';
const _choose = 'Choose the password you will sign in with from now on.';
final _chooseFirst = RegExp('^Your address is confirmed. Choose the password');
const _planted = 'the password of a thief';

/// A server where Camille signs in with a password.
FakeSupabase _withAccount() =>
    FakeSupabase()
      ..emailAccounts[_address] = FakeEmailAccount(password: _password);

/// An account with an address and a password, beside the Google one.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> start(WidgetTester tester, {FakeSupabase? server}) async {
    final zeni = await ZeniTester.start(
      tester,
      server: server ?? _withAccount(),
      signedIn: false,
    );
    await zeni.tap('Continue with email');
    return zeni;
  }

  Future<void> signIn(
    ZeniTester zeni, {
    String address = _address,
    String password = _password,
  }) async {
    await zeni.type('Email address', address);
    await zeni.type('Password', password);
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Sign in'));
  }

  Future<void> signOut(ZeniTester zeni) async {
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Sign out');
    await zeni.see('Continue with Google');
  }

  testWidgets('a new account opens once its address is confirmed by the link '
      'of the mail', (tester) async {
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    await zeni.tap('Create an account');
    await zeni.type('Your name', '  Cam  ');
    await zeni.type('Email address', ' $_address ');
    zeni.dontSee('Password');
    await zeni.tap('Create my account');
    await zeni.see(RegExp('We sent a mail to $_address'));
    zeni.dontSee('Hello Cam');
    expect(server.mails.single.to, _address);
    expect(server.mails.single.kind, 'signup');
    expect(
      '${server.mails.single.link}',
      startsWith('https://zeni-83bc3.web.app/dev/auth/confirm?code='),
    );

    await zeni.openLink(server.mails.single.appLink);
    await zeni.see(_chooseFirst);
    await zeni.see(_address);
    zeni.dontSee('Hello Cam');
    await zeni.type('New password', 'short');
    await zeni.tap('Save');
    await zeni.see('At least 10 characters');
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Hello Cam');
    await zeni.see('Welcome to Zeni');
    expect(server.data.profiles.single['display_name'], 'Cam');

    await zeni.tapIcon('Profile and settings');
    await zeni.see(_address);
    await zeni.see('Change password');

    await zeni.tap('Sign out');
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see('Hello Cam');
  });

  testWidgets('the password sent to create an account is another one each '
      'time, and opens nothing', (tester) async {
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    for (final address in [_address, 'alex@example.org']) {
      await zeni.tap('Create an account');
      await zeni.type('Your name', 'Cam');
      await zeni.type('Email address', address);
      await zeni.tap('Create my account');
      await zeni.see(RegExp('We sent a mail to $address'));
      await zeni.tap('Back to sign-in');
    }
    final [first!, second!] = [
      for (final account in server.emailAccounts.values) account.password,
    ];
    expect(first.length, greaterThan(40));
    expect(first, isNot(second));

    await zeni.openLink(server.mails.first.appLink);
    // The proof kept by the phone is the one of the last mail.
    await zeni.see(_expired);
    await zeni.openLink(server.mails.last.appLink);
    await zeni.see(_chooseFirst);
    expect(server.emailAccounts['alex@example.org']!.password, isNull);
  });

  testWidgets('the password planted by who signed up first with an address '
      'opens nothing once its owner has confirmed it', (tester) async {
    final server = FakeSupabase()
      ..data.forgetCamille()
      ..emailAccounts[_address] = FakeEmailAccount(
        password: _planted,
        isConfirmed: false,
      );
    final zeni = await start(tester, server: server);
    await signIn(zeni, password: _planted);
    await zeni.see(RegExp('^Confirm your address first'));

    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.tap('Create my account');
    await zeni.see(RegExp('We sent a mail to $_address'));
    // Like the server, which keeps the first one until then.
    expect(server.emailAccounts[_address]!.password, _planted);
    await zeni.openLink(server.mails.single.appLink);
    await zeni.see(_chooseFirst);

    // Even when the owner leaves before choosing theirs.
    await zeni.tapOn(find.byType(CloseButton));
    await signOut(zeni);
    await zeni.tap('Continue with email');
    await signIn(zeni, password: _planted);
    await zeni.see(_wrong);

    await zeni.tap('Forgot password?');
    await zeni.tap('Send the link');
    await zeni.openLink(server.mails.last.appLink);
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Your password is saved.');
    await signOut(zeni);
    await zeni.tap('Continue with email');
    await signIn(zeni, password: _planted);
    await zeni.see(_wrong);
    await signIn(zeni);
    await zeni.see(RegExp('^Hello '));
  });

  testWidgets('who closes the app before choosing a password gets another '
      'link', (tester) async {
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.type('Email address', _address);
    await zeni.tap('Create my account');
    await zeni.openLink(server.mails.single.appLink);
    await zeni.see(_chooseFirst);

    await zeni.relaunch();
    await zeni.see('Hello Cam');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Change password');
    await zeni.see(RegExp('never chosen.*Sign out.*Forgot password'));
    await zeni.back();
    await zeni.tap('Sign out');
    await zeni.tap('Continue with email');
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.openLink(server.mails.last.appLink);
    await zeni.see(_choose);
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Hello Cam');
  });

  testWidgets('a new account opens with the code of the mail, read on any '
      'device', (tester) async {
    const refused =
        'This code is not the right one, or no longer works. Check it, or '
        'ask for a new mail.';
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.type('Email address', _address);
    await zeni.tap('Create my account');
    final mail = server.mails.single;
    expect(mail.code, matches(r'^\d{6}$'));

    await zeni.tap('Continue');
    await zeni.see('Type the digits of the code of the mail.');
    expect(server.calls, isNot(contains('verify')));
    await zeni.type('Code of the mail', '000000');
    await zeni.tap('Continue');
    await zeni.see(refused);
    zeni.dontSee('Hello Cam');

    // As a reader spaces them out.
    final spaced = '${mail.code.substring(0, 3)} ${mail.code.substring(3)}';
    await zeni.type('Code of the mail', spaced);
    zeni.dontSee(refused);
    await zeni.tap('Continue');
    await zeni.see(_chooseFirst);
    await zeni.see(_address);
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Hello Cam');

    // A code only works once, and its link no longer does.
    await signOut(zeni);
    await zeni.openLink(mail.appLink);
    await zeni.see(_expired);
    await zeni.tap('Continue');
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see('Hello Cam');
  });

  testWidgets('a link opened on another device leaves the code of a new mail', (
    tester,
  ) async {
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.type('Email address', _address);
    await zeni.tap('Create my account');
    await zeni.see(RegExp('no longer once its link was opened'));
    final first = server.mails.single;
    server.openElsewhere(first);

    await zeni.type('Code of the mail', first.code);
    await zeni.tap('Continue');
    await zeni.see(RegExp('^This code is not the right one'));

    await zeni.tap('Send again');
    await zeni.see('A new mail is on its way.');
    await zeni.see(RegExp('^If $_address has an account'));
    expect(server.mails.last.kind, 'recovery');
    // Only the last code works.
    await zeni.type('Code of the mail', first.code);
    await zeni.tap('Continue');
    await zeni.see(RegExp('^This code is not the right one'));
    await zeni.type('Code of the mail', server.mails.last.code);
    await zeni.tap('Continue');
    await zeni.see(_choose);
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Hello Cam');
  });

  testWidgets('who never confirmed their address does it with the code of a '
      'new mail', (tester) async {
    final server = FakeSupabase()..data.forgetCamille();
    final zeni = await start(tester, server: server);
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.type('Email address', _address);
    await zeni.tap('Create my account');
    await zeni.tap('Send again');
    await zeni.see('A new mail is on its way.');
    expect(server.emailAccounts[_address]!.isConfirmed, isFalse);

    await zeni.type('Code of the mail', server.mails.last.code);
    await zeni.tap('Continue');
    await zeni.see(_choose);
    expect(server.emailAccounts[_address]!.isConfirmed, isTrue);
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Hello Cam');
  });

  testWidgets('a forgotten password is replaced with the code of a mail', (
    tester,
  ) async {
    const next = 'a brand new password';
    final zeni = await start(tester);
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.see(RegExp('^If $_address has an account'));

    zeni.server.failures['verify'] = const FakePostgrestError(
      'over_request_rate_limit',
      'Slow down',
      status: 429,
    );
    await zeni.type('Code of the mail', zeni.server.mails.single.code);
    await zeni.tap('Continue');
    await zeni.see('Too many tries. Wait a few minutes, then try again.');
    zeni.server.failures.clear();
    zeni.server.offline = true;
    await zeni.tap('Continue');
    await zeni.see('No connection. Check your network and try again.');
    zeni.server.offline = false;
    // The code was not tried: it is still good.
    await zeni.tap('Continue');
    await zeni.see(_choose);
    await zeni.type('New password', next);
    await zeni.tap('Save');
    await zeni.see('Hello Camille');

    await signOut(zeni);
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see(_wrong);
    await signIn(zeni, password: next);
    await zeni.see('Hello Camille');
  });

  testWidgets('who leaves the page of the code finds the sign-in form, and '
      'the app that was closed awaits no mail', (tester) async {
    final zeni = await start(tester);
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.tap('Back to sign-in');
    await zeni.see('Forgot password?');

    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.back();
    await zeni.see('Forgot password?');

    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.tapOn(find.byType(CloseButton));
    await zeni.see('Forgot password?');

    await zeni.openLink('/auth/code');
    await zeni.see(RegExp('^No mail is awaited any more'));
    await zeni.tap('Back to sign-in');
    await zeni.see('Forgot password?');
  });

  testWidgets('a mail that the server cannot send is told as it is', (
    tester,
  ) async {
    const notSent =
        'The mail could not be sent. Try again later, or sign in with Google.';
    final zeni = await start(tester);
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Cam');
    await zeni.type('Email address', 'new@example.org');
    for (final refusal in const [
      FakePostgrestError('email_address_not_authorized', 'Not in the team'),
      FakePostgrestError('over_email_send_rate_limit', 'Wait', status: 429),
      FakePostgrestError(
        'unexpected_failure',
        'Error sending confirmation email',
        status: 500,
      ),
    ]) {
      zeni.server.failures['signup'] = refusal;
      await zeni.tap('Create my account');
      await zeni.see(notSent);
      zeni.server.failures.clear();
      // Changing the form takes the message away.
      await zeni.type('Your name', 'Cam ${refusal.status}');
      zeni.dontSee(notSent);
    }

    await zeni.back();
    await zeni.tap('Forgot password?');
    zeni.server.failures['recover'] = const FakePostgrestError(
      'over_email_send_rate_limit',
      'Wait',
      status: 429,
    );
    await zeni.tap('Send the link');
    await zeni.see(notSent);
  });

  testWidgets('what cannot be an account is told before anything is sent', (
    tester,
  ) async {
    final zeni = await start(tester);
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Sign in'));
    await zeni.see('Enter an email address.');
    await zeni.see('Enter your password.');

    await zeni.tap('Create an account');
    await zeni.type('Email address', 'camille@example');
    await zeni.tap('Create my account');
    await zeni.see('Enter your name.');
    await zeni.see('Enter an email address.');
    expect(zeni.server.calls, isNot(contains('signup')));
    expect(zeni.server.mails, isEmpty);

    // Back leads to the sign-in form, then to the first page.
    await zeni.back();
    await zeni.see('Forgot password?');
    await zeni.back();
    await zeni.see('Continue with Google');
  });

  testWidgets('nothing tells whether an address has an account', (
    tester,
  ) async {
    final zeni = await start(tester);
    await signIn(zeni, password: 'another password');
    await zeni.see(_wrong);
    await signIn(zeni, address: 'nobody@example.org');
    await zeni.see(_wrong);

    // Creating an account on a taken address looks the same, without a mail.
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Someone else');
    await zeni.tap('Create my account');
    await zeni.see(RegExp('We sent a mail to nobody@example.org'));
    await zeni.tap('Back to sign-in');
    await zeni.tap('Create an account');
    await zeni.type('Your name', 'Someone else');
    await zeni.type('Email address', _address);
    await zeni.tap('Create my account');
    await zeni.see(RegExp('We sent a mail to $_address'));
    expect(
      [for (final mail in zeni.server.mails) mail.to],
      ['nobody@example.org'],
    );
    expect(zeni.server.emailAccounts[_address]!.password, _password);

    // And so does a forgotten password.
    await zeni.tap('Back to sign-in');
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', 'unknown@example.org');
    await zeni.tap('Send the link');
    await zeni.see(RegExp('If unknown@example.org has an account'));
    expect(zeni.server.mails, hasLength(1));
  });

  testWidgets('the address and the password open the account, and signing '
      'out closes it', (tester) async {
    final zeni = await start(tester);
    await signIn(zeni);
    await zeni.see('Hello Camille');
    await zeni.see('€1,438.40 spent of €1,900');

    await signOut(zeni);
    zeni.dontSee('Hello Camille');
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see('Hello Camille');
  });

  testWidgets('a forgotten password is replaced through the link of a mail', (
    tester,
  ) async {
    final zeni = await start(tester);
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.see(RegExp('If $_address has an account'));
    final mail = zeni.server.mails.single;
    expect(mail.kind, 'recovery');
    expect(mail.link.path, '/dev/auth/reset');

    await zeni.openLink(mail.appLink);
    await zeni.see(_choose);
    await zeni.type('New password', 'short');
    await zeni.tap('Save');
    await zeni.see('At least 10 characters');
    zeni.dontSee('Hello Camille');
    // The one it had is not a new one.
    await zeni.type('New password', _password);
    await zeni.tap('Save');
    await zeni.see('Choose another password, longer or harder to guess.');
    await zeni.type('New password', 'a brand new password');
    await zeni.tap('Save');
    await zeni.see('Your password is saved.');
    await zeni.see('Hello Camille');

    await signOut(zeni);
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see(_wrong);
    await signIn(zeni, password: 'a brand new password');
    await zeni.see('Hello Camille');

    // The link served once.
    await signOut(zeni);
    await zeni.openLink(mail.appLink);
    await zeni.see(_expired);
    zeni.dontSee(_choose);
  });

  testWidgets('a link that this phone did not ask for opens nothing', (
    tester,
  ) async {
    final zeni = await start(tester);
    for (final link in [
      '/dev/auth/confirm?code=someone-else',
      '/dev/auth/reset?code=someone-else',
      '/dev/auth/reset',
      '/dev/auth/confirm?error=access_denied&error_code=otp_expired',
    ]) {
      await zeni.openLink(link);
      await zeni.see(_expired);
      zeni.dontSee(_choose);
      await zeni.tap('Continue');
      await zeni.see('Continue with Google');
    }

    // Signed in, such a link changes nothing either.
    await zeni.tap('Continue with Google');
    await zeni.see('Hello Camille');
    await zeni.openLink('/dev/auth/reset?code=someone-else');
    await zeni.see('You are already signed in.');
    zeni.dontSee(_choose);
    await zeni.tap('Continue');
    await zeni.see('Hello Camille');
  });

  testWidgets('a link never takes the place of who is signed in', (
    tester,
  ) async {
    const other = 'alex@example.org';
    final server = _withAccount()
      ..emailAccounts[other] = FakeEmailAccount(password: _password);
    final zeni = await start(tester, server: server);
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', other);
    await zeni.tap('Send the link');
    await zeni.tap('Back to sign-in');
    await signIn(zeni);
    await zeni.see('Hello Camille');

    // This phone asked for it: the link would work.
    await zeni.openLink(server.mails.single.appLink);
    await zeni.see('You are already signed in.');
    zeni.dontSee(_choose);
    expect(server.email, _address);
    await zeni.tap('Continue');
    await zeni.tapIcon('Profile and settings');
    await zeni.see(_address);
  });

  testWidgets('the link of a second mail works on the page of the first', (
    tester,
  ) async {
    final zeni = await start(tester);
    await zeni.openLink('/dev/auth/reset?code=too-old');
    await zeni.see(_expired);
    await zeni.tap('Continue');
    await zeni.tap('Continue with email');
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    await zeni.openLink('/dev/auth/reset?error_code=otp_expired');
    await zeni.see(_expired);
    await zeni.openLink(zeni.server.mails.single.appLink);
    await zeni.see(_choose);
  });

  testWidgets('without a network, the link waits for it', (tester) async {
    final zeni = await start(tester);
    await zeni.tap('Forgot password?');
    await zeni.type('Email address', _address);
    await zeni.tap('Send the link');
    zeni.server.offline = true;
    await zeni.openLink(zeni.server.mails.single.appLink);
    await zeni.see('No connection. Check your network and try again.');
    zeni.server.offline = false;

    // Nor is it lost to a server that is busy or down.
    for (final (refusal, told) in const [
      (
        FakePostgrestError('over_request_rate_limit', 'Slow down', status: 429),
        'Too many tries. Wait a few minutes, then try again.',
      ),
      (
        FakePostgrestError('unexpected_failure', 'Down', status: 503),
        'No connection. Check your network and try again.',
      ),
    ]) {
      zeni.server.failures['token'] = refusal;
      await zeni.tap('Retry');
      await zeni.see(told);
      zeni.dontSee(_expired);
    }
    zeni.server.failures.clear();
    await zeni.tap('Retry');
    await zeni.see(_choose);
  });

  testWidgets('the password is changed by who knows the current one', (
    tester,
  ) async {
    final zeni = await start(tester);
    await signIn(zeni);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Change password');
    await zeni.see(_address);
    await zeni.type('Current password', 'not this one at all');
    await zeni.type('New password', 'a brand new password');
    await zeni.tap('Save');
    await zeni.see('This is not your current password.');
    expect(zeni.server.emailAccounts[_address]!.password, _password);

    await zeni.type('Current password', _password);
    await zeni.tap('Save');
    await zeni.see('Your password is saved.');
    await zeni.see('Sign out');
    expect(
      zeni.server.emailAccounts[_address]!.password,
      'a brand new password',
    );

    await zeni.tap('Sign out');
    await zeni.tap('Continue with email');
    await signIn(zeni, password: 'a brand new password');
    await zeni.see('Hello Camille');
  });

  testWidgets('an account opened with Google has no password to change', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, signedIn: false);
    await zeni.tap('Continue with Google');
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Sign out');
    zeni.dontSee('Change password');
  });

  testWidgets('too many tries and a lost network are told as they are', (
    tester,
  ) async {
    final zeni = await start(tester);
    zeni.server.failures['token'] = const FakePostgrestError(
      'over_request_rate_limit',
      'Slow down',
      status: 429,
    );
    await signIn(zeni);
    await zeni.see('Too many tries. Wait a few minutes, then try again.');
    zeni.server.failures.clear();

    zeni.server.offline = true;
    await signIn(zeni);
    await zeni.see('No connection. Check your network and try again.');
    zeni.server.offline = false;
    await signIn(zeni);
    await zeni.see('Hello Camille');
  });

  testWidgets('the link that opened the app is followed after the password', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(
      tester,
      server: _withAccount(),
      signedIn: false,
    );
    await zeni.openLink('/dev/invite?t=${DemoHousehold.invitationToken}');
    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see('You are already a member of Maison.');
  });

  testWidgets('an account with a password is deleted like any other', (
    tester,
  ) async {
    final zeni = await start(tester);
    await signIn(zeni);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Delete my account');
    await zeni.tapOn(find.widgetWithText(FilledButton, 'Delete my account'));
    await zeni.type('Type DELETE to confirm', 'delete');
    await zeni.tap('Delete');
    await zeni.see('Your account has been deleted.');
    await zeni.see('Continue with Google');
    expect(zeni.server.emailAccounts, isEmpty);

    await zeni.tap('Continue with email');
    await signIn(zeni);
    await zeni.see(_wrong);
  });
}
