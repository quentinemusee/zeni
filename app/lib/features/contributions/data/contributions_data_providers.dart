import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/contributions/data/contributions_remote_data_source.dart';
import 'package:zeni/features/contributions/data/drift_contributions_repository.dart';
import 'package:zeni/features/contributions/domain/repositories/contributions_repository.dart';

part 'contributions_data_providers.g.dart';

/// The contributions to the joint accounts of the user's groups.
@Riverpod(keepAlive: true)
ContributionsRepository contributionsRepository(Ref ref) =>
    DriftContributionsRepository(
      ref.watch(appDatabaseProvider),
      ContributionsRemoteDataSource(ref.watch(supabaseClientProvider)),
    );
