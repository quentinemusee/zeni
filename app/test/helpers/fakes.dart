import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/platform/android_app_settings.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

class MockAuthRepository extends Mock implements AuthRepository;

class MockProfileRepository extends Mock implements ProfileRepository;

class MockSpacesRepository extends Mock implements SpacesRepository;

class MockAccountsRepository extends Mock implements AccountsRepository;

class MockBankLinkRepository extends Mock implements BankLinkRepository;

class MockAndroidAppSettings extends Mock implements AndroidAppSettings;

/// Registers fallback values for `any()` matchers.
void registerFallbacks() {
  registerFallbackValue(AppLanguage.system);
  registerFallbackValue(AccountKind.checking);
  registerFallbackValue(const Money.eur(0));
  registerFallbackValue(const Institution(name: 'x', country: 'FR'));
}
