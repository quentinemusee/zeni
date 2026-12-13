import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/spaces/data/drift_spaces_repository.dart';
import 'package:zeni/features/spaces/data/selected_space_store.dart';
import 'package:zeni/features/spaces/data/spaces_remote_data_source.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

part 'spaces_data_providers.g.dart';

@Riverpod(keepAlive: true)
SpacesRepository spacesRepository(Ref ref) => DriftSpacesRepository(
  ref.watch(appDatabaseProvider),
  SpacesRemoteDataSource(ref.watch(supabaseClientProvider)),
);

@Riverpod(keepAlive: true)
SelectedSpaceStore selectedSpaceStore(Ref ref) => const SelectedSpaceStore();
