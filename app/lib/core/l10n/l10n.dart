import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:zeni/core/l10n/generated/app_localizations.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';

export 'package:zeni/core/l10n/generated/app_localizations.dart';

/// Shortcuts to the generated localizations.
extension L10nContext on BuildContext {
  /// The translations for the current locale.
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Locale-aware formatting of domain values.
extension L10nFormatting on AppLocalizations {
  /// Formats [money] with the currency symbol, following the current locale.
  String formatMoney(Money money) => NumberFormat.simpleCurrency(
    locale: localeName,
    name: money.currency.code,
    decimalDigits: money.currency.decimalDigits,
  ).format(money.majorUnits);

  /// Formats a calendar [date] (day, month, year) in the local time zone.
  String formatDate(DateTime date) =>
      DateFormat.yMMMd(localeName).format(date.toLocal());

  /// Formats a day of the year ([month] and [day], every year).
  String formatDayOfYear(int month, int day) =>
      DateFormat.MMMMd(localeName).format(DateTime(2000, month, day));

  /// The user-facing message for [failure].
  String failureMessage(Failure failure) => switch (failure) {
    NetworkFailure() => failureNetwork,
    CancelledFailure() => failureCancelled,
    UnauthorizedFailure() => failureUnauthorized,
    NotFoundFailure() => failureNotFound,
    UnexpectedFailure() => failureUnexpected,
    BankRateLimitedFailure() => failureBankRateLimited,
    BankUnavailableFailure() => failureBankUnavailable,
    BankConsentFailure() => failureBankConsent,
    BankNotConfiguredFailure() => failureBankNotConfigured,
    InvalidSplitFailure() => failureInvalidSplit,
    InvalidInputFailure() => failureInvalidInput,
  };
}
