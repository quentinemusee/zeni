import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/auth/domain/usecases/change_language.dart';
import 'package:zeni/features/auth/domain/usecases/sign_in_with_google.dart';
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
SignInWithGoogle signInWithGoogle(Ref ref) => SignInWithGoogle(
  ref.watch(authRepositoryProvider),
  ref.watch(syncUserDataProvider),
);

@riverpod
ChangeLanguage changeLanguage(Ref ref) => ChangeLanguage(
  ref.watch(authRepositoryProvider),
  ref.watch(profileRepositoryProvider),
);

/// The signed-in user id, or `null`.
@Riverpod(keepAlive: true)
Stream<String?> authUserId(Ref ref) =>
    ref.watch(authRepositoryProvider).watchUserId();

/// The signed-in user's cached profile, or `null`.
@riverpod
Stream<UserProfile?> currentProfile(Ref ref) {
  final userId = ref.watch(authUserIdProvider).value;
  if (userId == null) return Stream.value(null);
  return ref.watch(profileRepositoryProvider).watchProfile(userId);
}

/// The locale forced by the user, or `null` to follow the device.
@riverpod
Locale? appLocale(Ref ref) {
  final code = ref.watch(currentProfileProvider).value?.language.code;
  return code == null ? null : Locale(code);
}

/// The translations, for what is worked out above the widgets.
@riverpod
AppLocalizations translations(Ref ref) => lookupAppLocalizations(
  ref.watch(appLocaleProvider) ??
      basicLocaleListResolution(
        WidgetsBinding.instance.platformDispatcher.locales,
        AppLocalizations.supportedLocales,
      ),
);
