import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/auth/domain/usecases/change_income.dart';
import 'package:zeni/features/auth/domain/usecases/change_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';
import 'package:zeni/features/auth/domain/usecases/email_sign_in.dart';
import 'package:zeni/features/auth/domain/usecases/sync_user_data.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

part 'auth_providers.g.dart';

@Riverpod(keepAlive: true)
SyncUserData syncUserData(Ref ref) => SyncUserData(
  ref.watch(authRepositoryProvider),
  ref.watch(profileRepositoryProvider),
  ref.watch(spacesRepositoryProvider),
);

@riverpod
ChangeLanguage changeLanguage(Ref ref) => ChangeLanguage(
  ref.watch(authRepositoryProvider),
  ref.watch(profileRepositoryProvider),
);

@riverpod
ChangeName changeName(Ref ref) => ChangeName(
  ref.watch(authRepositoryProvider),
  ref.watch(profileRepositoryProvider),
);

@riverpod
ChangeIncome changeIncome(Ref ref) => ChangeIncome(
  ref.watch(authRepositoryProvider),
  ref.watch(profileRepositoryProvider),
);

@riverpod
SignInWithEmail signInWithEmail(Ref ref) =>
    SignInWithEmail(ref.watch(authRepositoryProvider));

@riverpod
CreateAccount createAccount(Ref ref) =>
    CreateAccount(ref.watch(authRepositoryProvider));

@riverpod
OpenMailCode openMailCode(Ref ref) =>
    OpenMailCode(ref.watch(authRepositoryProvider));

/// The mail that the user was told to read, and whose code they may type.
typedef AwaitedMail = ({String email, AuthLink link});

/// The mail awaited now, or `null`. Kept while the app runs: an address is
/// no secret, and the page that asks for the code would otherwise forget it
/// when the user leaves to read the mail.
@Riverpod(keepAlive: true)
class MailAwaited extends _$MailAwaited {
  @override
  AwaitedMail? build() => null;

  /// Awaits the mail that [link] tells, sent to [email].
  void expect(String email, AuthLink link) =>
      state = (email: email.trim(), link: link);

  /// Awaits nothing more.
  void forget() => state = null;
}

@riverpod
AskPasswordReset askPasswordReset(Ref ref) =>
    AskPasswordReset(ref.watch(authRepositoryProvider));

@riverpod
OpenAuthLink openAuthLink(Ref ref) =>
    OpenAuthLink(ref.watch(authRepositoryProvider));

@riverpod
ChoosePassword choosePassword(Ref ref) =>
    ChoosePassword(ref.watch(authRepositoryProvider));

@riverpod
ChangePassword changePassword(Ref ref) =>
    ChangePassword(ref.watch(authRepositoryProvider));

/// Whether the last session ended without the user asking for it.
@riverpod
Stream<bool> sessionLost(Ref ref) =>
    ref.watch(authRepositoryProvider).watchSessionLost();

/// The address of the account of the signed-in user, or `null`.
@riverpod
String? currentEmail(Ref ref) {
  ref.watch(authUserIdProvider);
  return ref.watch(authRepositoryProvider).currentEmail;
}

/// Whether the signed-in user signs in with their address, and so has a
/// password to change.
@riverpod
bool hasPassword(Ref ref) {
  ref.watch(authUserIdProvider);
  return ref.watch(authRepositoryProvider).hasPassword;
}

/// The signed-in user's cached profile, or `null`.
@Riverpod(keepAlive: true)
Stream<UserProfile?> currentProfile(Ref ref) {
  final userId = ref.watch(authUserIdProvider);
  if (userId == null) return Stream.value(null);
  return ref.watch(profileRepositoryProvider).watchProfile(userId);
}

/// The locale forced by the user, or `null` to follow the device.
@Riverpod(keepAlive: true)
Locale? appLocale(Ref ref) => localeOf(ref.watch(currentProfileProvider).value);

/// The locale that the user of [profile] forced, or `null`.
Locale? localeOf(UserProfile? profile) => switch (profile?.language.code) {
  final code? => Locale(code),
  null => null,
};

/// The translations, for what is worked out above the widgets.
@Riverpod(keepAlive: true)
AppLocalizations translations(Ref ref) =>
    translationsIn(ref.watch(appLocaleProvider));

/// The translations in [locale], or in the language of the phone.
AppLocalizations translationsIn(Locale? locale) => lookupAppLocalizations(
  locale ??
      basicLocaleListResolution(
        WidgetsBinding.instance.platformDispatcher.locales,
        AppLocalizations.supportedLocales,
      ),
);
