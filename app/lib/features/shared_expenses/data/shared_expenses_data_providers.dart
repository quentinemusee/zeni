import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/shared_expenses/data/drift_shared_expenses_repository.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_remote_data_source.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';

part 'shared_expenses_data_providers.g.dart';

@Riverpod(keepAlive: true)
SharedExpensesRepository sharedExpensesRepository(Ref ref) =>
    DriftSharedExpensesRepository(
      ref.watch(appDatabaseProvider),
      SharedExpensesRemoteDataSource(ref.watch(supabaseClientProvider)),
    );
