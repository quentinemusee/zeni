import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/accounts/data/accounts_tables.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/auth/data/profiles_table.dart';
import 'package:zeni/features/budgets/data/budgets_tables.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/provisions/data/provisions_tables.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_tables.dart';
import 'package:zeni/features/sharing/data/sharing_tables.dart';
import 'package:zeni/features/spaces/data/spaces_table.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/data/transactions_tables.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

part 'app_database.g.dart';

/// The local cache: the only source the interface reads from.
///
/// Encrypted with SQLCipher in milestone 8.
@DriftDatabase(
  tables: [
    ProfilesTable,
    SpacesTable,
    AccountsTable,
    BankConnectionsTable,
    NetWorthTable,
    TransactionsTable,
    TransactionSplitsTable,
    CategoriesTable,
    CategorizationRulesTable,
    BudgetMonthsTable,
    MonthSummariesTable,
    BudgetProgressTable,
    SavingsGoalProgressTable,
    ProvisionsTable,
    RecurringSeriesTable,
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
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Opens the on-device database, or [executor] in tests.
  new([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'zeni'));

  @override
  int get schemaVersion => 12;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.createTable(accountsTable);
        await migrator.createTable(bankConnectionsTable);
        await migrator.createTable(netWorthTable);
      } else if (from < 3) {
        await migrator.addColumn(
          accountsTable,
          accountsTable.expectedBalanceCents,
        );
        await migrator.addColumn(
          netWorthTable,
          netWorthTable.expectedBalanceCents,
        );
      }
      if (from < 4) {
        await migrator.createTable(transactionsTable);
        await migrator.createTable(transactionSplitsTable);
        await migrator.createTable(categoriesTable);
        await migrator.createTable(categorizationRulesTable);
      } else if (from < 5) {
        await migrator.addColumn(transactionsTable, transactionsTable.version);
      }
      if (from < 6) {
        await migrator.createTable(budgetMonthsTable);
        await migrator.createTable(monthSummariesTable);
        await migrator.createTable(budgetProgressTable);
        await migrator.createTable(savingsGoalProgressTable);
      }
      if (from < 7) {
        await migrator.createTable(provisionsTable);
        await migrator.createTable(recurringSeriesTable);
        await migrator.createTable(balanceHeadersTable);
        await migrator.createTable(provisionLinksTable);
      } else if (from < 8) {
        // A cache: the provisions are fetched again.
        await migrator.deleteTable(provisionsTable.actualTableName);
        await migrator.createTable(provisionsTable);
      }
      if (from < 9) {
        // Caches: fetched again with their new columns.
        await migrator.deleteTable(spacesTable.actualTableName);
        await migrator.createTable(spacesTable);
        await migrator.deleteTable(netWorthTable.actualTableName);
        await migrator.createTable(netWorthTable);
        await migrator.createTable(spaceMembersTable);
        await migrator.createTable(spaceRequestsTable);
        await migrator.createTable(accountVisibilitiesTable);
      }
      if (from < 10) {
        await migrator.createTable(accountSourcesTable);
      }
      if (from < 11) {
        // Tables created above already have the new columns.
        if (from >= 4) {
          await migrator.addColumn(
            transactionsTable,
            transactionsTable.sharedSpaceId,
          );
          await migrator.addColumn(transactionsTable, transactionsTable.paidBy);
        }
        if (from >= 9) {
          await migrator.addColumn(spacesTable, spacesTable.expenseSplit);
        }
        await migrator.createTable(sharedExpensesTable);
        await migrator.createTable(expenseSharesTable);
        await migrator.createTable(settlementsTable);
        await migrator.createTable(memberBalancesTable);
        await migrator.createTable(settleTransfersTable);
      }
      if (from >= 2 && from < 12) {
        await migrator.addColumn(accountsTable, accountsTable.isCard);
      }
    },
  );

  /// Deletes every cached row, for example at sign-out.
  Future<void> clearAll() => transaction(() async {
    for (final table in allTables) {
      await delete(table).go();
    }
  });
}

/// The app-wide database instance.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
}
