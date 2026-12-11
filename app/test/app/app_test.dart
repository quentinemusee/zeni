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
    test('sends signed-out users to the sign-in screen', () {
      expect(authRedirect(signedIn: false, location: '/'), '/sign-in');
      expect(authRedirect(signedIn: false, location: '/sign-in'), isNull);
    });

    test('sends signed-in users away from the sign-in screen', () {
      expect(authRedirect(signedIn: true, location: '/sign-in'), '/');
      expect(authRedirect(signedIn: true, location: '/settings'), isNull);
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
