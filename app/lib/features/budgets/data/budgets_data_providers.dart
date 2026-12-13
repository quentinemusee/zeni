import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/budgets/data/drift_budgets_repository.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';

part 'budgets_data_providers.g.dart';

@Riverpod(keepAlive: true)
BudgetsRepository budgetsRepository(Ref ref) => DriftBudgetsRepository(
  ref.watch(appDatabaseProvider),
  BudgetsRemoteDataSource(ref.watch(supabaseClientProvider)),
);
