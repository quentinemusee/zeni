import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/auth/data/drift_profile_repository.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/auth/data/profile_remote_data_source.dart';
import 'package:zeni/features/auth/data/supabase_auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

part 'auth_data_providers.g.dart';

@Riverpod(keepAlive: true)
GoogleIdTokenSource googleIdTokenSource(Ref ref) =>
    GoogleIdTokenSource(serverClientId: AppConfig.googleWebClientId);

@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) {
  final client = ref.watch(supabaseClientProvider);
  return SupabaseAuthRepository(
    client.auth,
    client.functions,
    ref.watch(googleIdTokenSourceProvider),
  );
}

@Riverpod(keepAlive: true)
ProfileRepository profileRepository(Ref ref) => DriftProfileRepository(
  ref.watch(appDatabaseProvider),
  ProfileRemoteDataSource(ref.watch(supabaseClientProvider)),
);
