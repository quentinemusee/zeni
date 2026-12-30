import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/auth/data/drift_profile_repository.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/auth/data/profile_remote_data_source.dart';
import 'package:zeni/features/auth/data/supabase_auth_repository.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

part 'auth_data_providers.g.dart';

/// The pages of the website that the link of a mail leads to; they open the
/// app, as an App Link does.
Uri authLink(AuthLink link, {required bool dev}) =>
    Uri.https(AppConfig.website, link.path(dev: dev));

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
    confirmPage: authLink(AuthLink.confirm, dev: AppConfig.isDev),
    resetPage: authLink(AuthLink.reset, dev: AppConfig.isDev),
  );
}

@Riverpod(keepAlive: true)
ProfileRepository profileRepository(Ref ref) => DriftProfileRepository(
  ref.watch(appDatabaseProvider),
  ProfileRemoteDataSource(ref.watch(supabaseClientProvider)),
);
