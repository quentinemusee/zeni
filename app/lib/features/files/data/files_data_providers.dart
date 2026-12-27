import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/files/data/drift_imports_repository.dart';
import 'package:zeni/features/files/data/imports_remote_data_source.dart';
import 'package:zeni/features/files/domain/repositories/imports_repository.dart';

part 'files_data_providers.g.dart';

/// The operations that files bring to the accounts.
@Riverpod(keepAlive: true)
ImportsRepository importsRepository(Ref ref) => DriftImportsRepository(
  ref.watch(appDatabaseProvider),
  ImportsRemoteDataSource(ref.watch(supabaseClientProvider)),
);
