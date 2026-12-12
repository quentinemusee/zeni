import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/transactions/data/drift_transactions_repository.dart';
import 'package:zeni/features/transactions/data/transactions_remote_data_source.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

part 'transactions_data_providers.g.dart';

@Riverpod(keepAlive: true)
TransactionsRepository transactionsRepository(Ref ref) =>
    DriftTransactionsRepository(
      ref.watch(appDatabaseProvider),
      TransactionsRemoteDataSource(ref.watch(supabaseClientProvider)),
    );
