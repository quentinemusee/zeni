import 'package:mocktail/mocktail.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

class MockAuthRepository extends Mock implements AuthRepository;

class MockProfileRepository extends Mock implements ProfileRepository;

class MockSpacesRepository extends Mock implements SpacesRepository;

/// Registers fallback values for `any()` matchers.
void registerFallbacks() {
  registerFallbackValue(AppLanguage.system);
}
