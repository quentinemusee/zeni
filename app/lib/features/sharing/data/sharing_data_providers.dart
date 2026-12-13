import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/sharing/data/drift_sharing_repository.dart';
import 'package:zeni/features/sharing/data/sharing_realtime.dart';
import 'package:zeni/features/sharing/data/sharing_remote_data_source.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';

part 'sharing_data_providers.g.dart';

@Riverpod(keepAlive: true)
SharingRepository sharingRepository(Ref ref) => DriftSharingRepository(
  ref.watch(appDatabaseProvider),
  SharingRemoteDataSource(ref.watch(supabaseClientProvider)),
);

@Riverpod(keepAlive: true)
SharingRealtime sharingRealtime(Ref ref) =>
    SharingRealtime(ref.watch(supabaseClientProvider));
