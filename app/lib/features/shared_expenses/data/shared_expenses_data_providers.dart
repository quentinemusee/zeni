import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/shared_expenses/data/drift_shared_expenses_repository.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_remote_data_source.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';

part 'shared_expenses_data_providers.g.dart';

/// The shared expenses and the repayments as the user left them: what the
/// server said, with the changes kept on the phone above it.
@Riverpod(keepAlive: true)
SharedExpensesRepository sharedExpensesRepository(Ref ref) =>
    DriftSharedExpensesRepository(
      ref.watch(appDatabaseProvider),
      SharedExpensesRemoteDataSource(ref.watch(supabaseClientProvider)),
      waiting: ref.watch(waitingChangesRepositoryProvider).watch,
    );

/// The shared expenses and the repayments as the server said them, for what
/// leaves the app and for the repayments the user has seen.
@Riverpod(keepAlive: true)
SharedExpensesRepository savedSharedExpensesRepository(Ref ref) =>
    DriftSharedExpensesRepository(
      ref.watch(appDatabaseProvider),
      SharedExpensesRemoteDataSource(ref.watch(supabaseClientProvider)),
    );
