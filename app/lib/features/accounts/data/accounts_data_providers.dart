import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/accounts/data/accounts_remote_data_source.dart';
import 'package:zeni/features/accounts/data/bank_functions_data_source.dart';
import 'package:zeni/features/accounts/data/drift_accounts_repository.dart';
import 'package:zeni/features/accounts/data/supabase_bank_link_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';

part 'accounts_data_providers.g.dart';

/// The accounts as the user left them: what the server said, with the
/// balances noted without a connection above it.
@Riverpod(keepAlive: true)
AccountsRepository accountsRepository(Ref ref) => DriftAccountsRepository(
  ref.watch(appDatabaseProvider),
  AccountsRemoteDataSource(ref.watch(supabaseClientProvider)),
  waiting: ref.watch(waitingChangesRepositoryProvider).watch,
);

/// The accounts as the server said them, for what leaves the app.
@Riverpod(keepAlive: true)
AccountsRepository savedAccountsRepository(Ref ref) => DriftAccountsRepository(
  ref.watch(appDatabaseProvider),
  AccountsRemoteDataSource(ref.watch(supabaseClientProvider)),
);

@Riverpod(keepAlive: true)
BankLinkRepository bankLinkRepository(Ref ref) => SupabaseBankLinkRepository(
  BankFunctionsDataSource(ref.watch(supabaseClientProvider)),
);
