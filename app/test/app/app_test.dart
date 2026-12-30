import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:zeni/app/router/app_router.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';

final _noBreak = RegExp(r'[\u00a0\u202f]');

void main() {
  group('authRedirect', () {
    String? redirect(String location, {required bool signedIn}) =>
        authRedirect(signedIn: signedIn, uri: Uri.parse(location));

    test('sends signed-out users to the sign-in screen', () {
      expect(redirect('/', signedIn: false), '/sign-in');
      expect(redirect('/settings', signedIn: false), '/sign-in');
      expect(redirect('/sign-in', signedIn: false), isNull);
    });

    test('sends signed-in users away from the sign-in screen', () {
      expect(redirect('/sign-in', signedIn: true), '/');
      expect(redirect('/settings', signedIn: true), isNull);
    });

    test('follows the link that opened the app once signed in', () {
      for (final link in [
        '/invite?t=abc',
        '/dev/invite?t=abc',
        '/bank/return?code=1&state=2',
        '/dev/bank/return?code=1&state=2',
      ]) {
        final signIn = redirect('https://zeni.test$link', signedIn: false)!;
        expect(Uri.parse(signIn).path, '/sign-in');
        expect(redirect(signIn, signedIn: true), link);
      }
    });

    test('leaves the links of the mails to their page', () {
      for (final link in [
        '/auth/confirm?code=1',
        '/auth/reset?code=1',
        '/dev/auth/confirm?code=1',
        '/dev/auth/reset?error=access_denied',
      ]) {
        for (final signedIn in [true, false]) {
          expect(redirect(link, signedIn: signedIn), isNull);
        }
      }
    });

    test('keeps the link through the sign-in with an address', () {
      final signIn = Uri(
        path: '/sign-in/email',
        queryParameters: {'from': '/invite?t=abc'},
      );
      expect(redirect('$signIn', signedIn: false), isNull);
      expect(redirect('$signIn', signedIn: true), '/invite?t=abc');
    });

    test('only follows the links of the app', () {
      for (final other in ['https://evil.test/invite?t=1', '/settings', '::']) {
        final signIn = Uri(path: '/sign-in', queryParameters: {'from': other});
        expect(redirect('$signIn', signedIn: true), '/');
      }
    });
  });

  group('L10nFormatting', () {
    setUpAll(initializeDateFormatting);

    test('formats money per locale', () async {
      final fr = await AppLocalizations.delegate.load(const Locale('fr'));
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      // French uses a narrow no-break space as the thousands separator.
      expect(
        fr.formatMoney(const Money.eur(123456)).replaceAll(_noBreak, ' '),
        '1 234,56 €',
      );
      expect(en.formatMoney(const Money.eur(-1050)), '-€10.50');
    });

    test('translates every failure', () async {
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      final messages = {
        for (final failure in const <Failure>[
          NetworkFailure(),
          CancelledFailure(),
          UnauthorizedFailure(),
          NotFoundFailure(),
          UnexpectedFailure('x'),
        ])
          en.failureMessage(failure),
      };
      expect(messages, hasLength(5));
    });
  });
}
