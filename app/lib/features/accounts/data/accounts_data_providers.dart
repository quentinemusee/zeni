import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/accounts/data/accounts_remote_data_source.dart';
import 'package:zeni/features/accounts/data/bank_functions_data_source.dart';
import 'package:zeni/features/accounts/data/drift_accounts_repository.dart';
import 'package:zeni/features/accounts/data/supabase_bank_link_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';

part 'accounts_data_providers.g.dart';

@Riverpod(keepAlive: true)
AccountsRepository accountsRepository(Ref ref) => DriftAccountsRepository(
  ref.watch(appDatabaseProvider),
  AccountsRemoteDataSource(ref.watch(supabaseClientProvider)),
);

@Riverpod(keepAlive: true)
BankLinkRepository bankLinkRepository(Ref ref) => SupabaseBankLinkRepository(
  BankFunctionsDataSource(ref.watch(supabaseClientProvider)),
);
