import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/transactions/data/drift_transactions_repository.dart';
import 'package:zeni/features/transactions/data/transactions_remote_data_source.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

part 'transactions_data_providers.g.dart';

/// The transactions as the user left them: what the server said, with the
/// changes kept on the phone above it.
@Riverpod(keepAlive: true)
TransactionsRepository transactionsRepository(Ref ref) =>
    DriftTransactionsRepository(
      ref.watch(appDatabaseProvider),
      TransactionsRemoteDataSource(ref.watch(supabaseClientProvider)),
      waiting: ref.watch(waitingChangesRepositoryProvider).watch,
    );

/// The transactions as the server said them, for what leaves the app (a
/// file, the widget) and for the figures the server works out.
@Riverpod(keepAlive: true)
TransactionsRepository savedTransactionsRepository(Ref ref) =>
    DriftTransactionsRepository(
      ref.watch(appDatabaseProvider),
      TransactionsRemoteDataSource(ref.watch(supabaseClientProvider)),
    );
