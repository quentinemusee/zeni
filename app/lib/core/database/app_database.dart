import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/database/last_sync_table.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/data/accounts_tables.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/auth/data/profiles_table.dart';
import 'package:zeni/features/budgets/data/budgets_tables.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/contributions/data/contributions_table.dart';
import 'package:zeni/features/files/data/imports_table.dart';
import 'package:zeni/features/notifications/data/notifications_tables.dart';
import 'package:zeni/features/provisions/data/provisions_tables.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_tables.dart';
import 'package:zeni/features/sharing/data/sharing_tables.dart';
import 'package:zeni/features/spaces/data/spaces_table.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/data/transactions_tables.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

part 'app_database.g.dart';

/// The local cache: the only source the interface reads from. Its file is
/// encrypted (see [CacheFile]).
@DriftDatabase(
  tables: [
    LastSyncTable,
    ProfilesTable,
    SpacesTable,
    AccountsTable,
    BankConnectionsTable,
    NetWorthTable,
    ConvertedNetWorthTable,
    TransactionsTable,
    TransactionSplitsTable,
    CategoriesTable,
    CategorizationRulesTable,
    BudgetMonthsTable,
    MonthSummariesTable,
    BudgetProgressTable,
    SavingsGoalProgressTable,
    UncountedSpendingTable,
    ProvisionsTable,
    RecurringSeriesTable,
    IgnoredSeriesTable,
    BalanceHeadersTable,
    ProvisionLinksTable,
    SpaceMembersTable,
    SpaceRequestsTable,
    AccountVisibilitiesTable,
    AccountSourcesTable,
    SharedExpensesTable,
    ExpenseSharesTable,
    SettlementsTable,
    MemberBalancesTable,
    SettleTransfersTable,
    ContributionsTable,
    ImportsTable,
    NotificationsTable,
    AlertSettingsTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Opens the cache that [e] gives access to.
  new(super.e);

  /// To increase each time a table changes: the file of another version is
  /// thrown away, and the next sync fills a new one.
  static const version = 22;

  bool _isClosed = false;

  @override
  int get schemaVersion => version;

  @override
  Future<void> close() {
    _isClosed = true;
    return super.close();
  }

  /// Every statement comes through here. What drift says of a closed database
  /// depends on how far the statement went.
  @override
  Future<T> doWhenOpened<T>(FutureOr<T> Function(QueryExecutor e) fn) async {
    try {
      return await super.doWhenOpened(fn);
    } on Object {
      if (_isClosed) throw const SessionIsOver();
      rethrow;
    }
  }
}

/// What an answer finds when it comes after the sign-out: the cache it was for
/// is gone, as it should be.
final class SessionIsOver implements Exception {
  /// Creates the exception.
  const new();
}

/// The cache of the signed-in user. Nothing is left on the phone once their
/// session is over, whether they closed it or the server did.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  // Each session has its own, with its own access to the file.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final file = ref.watch(cacheFileProvider);
  final userId = ref.watch(authUserIdProvider);
  if (userId == null) unawaited(file.delete());
  final database = AppDatabase(
    userId == null
        ? NativeDatabase.memory()
        : file.open(userId, version: AppDatabase.version),
  );
  // What still writes for the previous user fails instead of reaching the
  // cache of the next one.
  ref.onDispose(() => unawaited(file.close(database)));
  return database;
}
