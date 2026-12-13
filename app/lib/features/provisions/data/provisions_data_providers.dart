import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/provisions/data/drift_provisions_repository.dart';
import 'package:zeni/features/provisions/data/provisions_remote_data_source.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';

part 'provisions_data_providers.g.dart';

@Riverpod(keepAlive: true)
ProvisionsRepository provisionsRepository(Ref ref) => DriftProvisionsRepository(
  ref.watch(appDatabaseProvider),
  ProvisionsRemoteDataSource(ref.watch(supabaseClientProvider)),
);
