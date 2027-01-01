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
  /// Loads the names of the months and of the days, as any page does: to call
  /// first where there is none, a date cannot be formatted without them.
  Future<void> loadDates() async {
    for (final delegate in AppLocalizations.localizationsDelegates) {
      await delegate.load(Locale(localeName));
    }
  }

  /// What stands before the cents, in what the user types and in the tables of
  /// an export.
  String get decimalSeparator => localeName.startsWith('fr') ? ',' : '.';

  /// Formats [money] with the currency symbol, following the current locale.
  String formatMoney(Money money) => _currencyFormat(
    localeName,
    money.currency.code,
    money.currency.decimalDigits,
  ).format(money.majorUnits);

  /// Formats an amount of [cents] without a currency.
  String formatHundredths(int cents) => NumberFormat.decimalPatternDigits(
    locale: localeName,
    decimalDigits: 2,
  ).format(cents / 100);

  /// Formats [money] to the cent, and leaves the cents out when there are
  /// none: `72 €`, `69,90 €`. Never an approximation.
  String formatShortMoney(Money money) {
    final digits = money.currency.decimalDigits;
    var unit = 1;
    for (var i = 0; i < digits; i++) {
      unit *= 10;
    }
    return _currencyFormat(
      localeName,
      money.currency.code,
      money.cents % unit == 0 ? 0 : digits,
    ).format(money.majorUnits);
  }

  /// Formats [money] without cents: only for what is an estimate, and says
  /// so (`≈`, an average).
  String formatRoundMoney(Money money) => _currencyFormat(
    localeName,
    money.currency.code,
    0,
  ).format(money.majorUnits);

  /// Formats a calendar [date] (day, month, year) in the local time zone.
  String formatDate(DateTime date) =>
      DateFormat.yMMMd(localeName).format(date.toLocal());

  /// Formats a day of the year ([month] and [day], every year).
  String formatDayOfYear(int month, int day) =>
      DateFormat.MMMMd(localeName).format(DateTime(2000, month, day));

  /// Formats a [date] near today, without its year: `9 déc.`.
  String formatShortDate(DateTime date) =>
      DateFormat.MMMd(localeName).format(date);

  /// Formats the time of day of [date]: `18:02`, `6:02 PM`.
  String formatTime(DateTime date) =>
      DateFormat.jm(localeName).format(date.toLocal());

  /// When what the screens show was fetched, seen from [today].
  String formatDataDate(DateTime date, DateTime today) => syncDataDate(
    switch (_daysBetween(today, date.toLocal())) {
      0 => 'today',
      -1 => 'yesterday',
      _ => 'other',
    },
    formatTime(date),
    formatShortDate(date.toLocal()),
  );

  /// Formats a [date] for the title of a day, seen from [today]: `Hier`,
  /// `mardi 9 décembre`, with the year when it is not the current one.
  String formatDay(DateTime date, DateTime today) =>
      switch (_daysBetween(today, date)) {
        0 => dayToday,
        -1 => dayYesterday,
        1 => dayTomorrow,
        _ =>
          (date.year == today.year
                  ? DateFormat.MMMMEEEEd(localeName)
                  : DateFormat.yMMMMEEEEd(localeName))
              .format(date),
      };

  /// When something happened, as short as it can be: the time of day when it
  /// was [today], `Hier`, `9 déc.`.
  String formatSince(DateTime date, DateTime today) {
    final local = date.toLocal();
    return switch (_daysBetween(today, local)) {
      0 => formatTime(date),
      -1 => dayYesterday.capitalized,
      _ => formatShortDate(local),
    };
  }

  /// How far a due [date] is from [today]: `demain`, `dans 12 jours`, `en
  /// retard de 2 jours`.
  String formatDue(DateTime date, DateTime today) {
    final days = _daysBetween(today, date);
    if (days == 0) return dayToday;
    if (days == 1) return dayTomorrow;
    return days < 0 ? dueLate(-days) : dueIn(days);
  }

  /// The name of the month of [date], with its year unless it is [today]'s.
  String formatMonth(DateTime date, DateTime today) => date.year == today.year
      ? DateFormat.MMMM(localeName).format(date)
      : formatMonthOfYear(date);

  /// The name of the month of [date] with its year: `novembre 2026`.
  String formatMonthOfYear(DateTime date) =>
      DateFormat.yMMMM(localeName).format(date);

  /// The short name of the month of [date]: `déc.`.
  String formatShortMonth(DateTime date) =>
      DateFormat.MMM(localeName).format(date);

  static int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  static final _currencyFormats = <(String, String, int), NumberFormat>{};

  /// Building a format is slow; a list of transactions asks for hundreds.
  static NumberFormat _currencyFormat(String locale, String code, int digits) =>
      _currencyFormats[(locale, code, digits)] ??= NumberFormat.simpleCurrency(
        locale: locale,
        name: code,
        decimalDigits: digits,
      );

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
    WrongCredentialsFailure() => failureWrongCredentials,
    EmailTakenFailure() => failureEmailTaken,
    WeakPasswordFailure() => failureWeakPassword,
    EmailNotConfirmedFailure() => failureEmailNotConfirmed,
    TooManyAttemptsFailure() => failureTooManyAttempts,
    MailNotSentFailure() => failureMailNotSent,
    AlreadySignedInFailure() => failureAlreadySignedIn,
    LinkExpiredFailure() => failureLinkExpired,
    WrongCodeFailure() => failureWrongCode,
  };
}

/// Text helpers for translated fragments.
extension Capitalized on String {
  /// This text with a capital first letter: `mardi 9` becomes `Mardi 9`.
  String get capitalized =>
      isEmpty ? this : this[0].toUpperCase() + substring(1);
}
