import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/files/domain/entities/export_table.dart';
import 'package:zeni/features/files/presentation/export_book.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

part 'exports_controller.g.dart';

/// Saves what the phone knows in files for the spreadsheets, online or not.
@riverpod
class ExportsController extends _$ExportsController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Lets the user save the table of [transactions].
  Future<SaveOutcome?> saveTransactions(
    AppLocalizations l10n,
    List<AccountTransaction> transactions,
  ) => _save(l10n, (book) async {
    final name = l10n.exportFiles.split(', ').first;
    // As the server has them: the list may show changes the phone keeps.
    final saved = {
      for (final transaction
          in await ref
              .read(savedTransactionsRepositoryProvider)
              .watchTransactions()
              .first)
        transaction.id: transaction,
    };
    return (
      name: 'zeni-$name',
      tables: {
        name: book.transactions([
          for (final transaction in transactions)
            saved[transaction.id] ?? transaction,
        ]),
      },
    );
  });

  /// Lets the user save everything; `null` when there is nothing.
  Future<SaveOutcome?> saveEverything(AppLocalizations l10n) =>
      _save(l10n, (book) async {
        final transactions = ref.read(savedTransactionsRepositoryProvider);
        final budgets = ref.read(budgetsRepositoryProvider);
        final provisions = ref.read(provisionsRepositoryProvider);
        final sharedExpenses = ref.read(savedSharedExpensesRepositoryProvider);
        final today = ref.read(clockProvider);
        final spaces = book.spaces.values;
        final overviews = [
          for (final space in spaces)
            ?await budgets
                .watchOverview(
                  space.id,
                  BudgetMonth.containing(
                    today,
                    startDay: space.budgetMonthStartDay,
                  ),
                )
                .first,
        ];
        final tables = [
          book.transactions(await transactions.watchTransactions().first),
          book.accountsTable(),
          book.budgets(overviews),
          book.goals(overviews),
          book.regular({
            for (final space in spaces)
              space.id: await provisions.watchProvisions(space.id).first,
          }),
          book.rules(await transactions.watchRules().first),
          book.settlements([
            for (final space in spaces)
              ...await sharedExpenses.watchSettlements(space.id).first,
          ]),
        ];
        return (
          name: 'zeni',
          tables: Map.fromIterables(l10n.exportFiles.split(', '), tables),
        );
      });

  /// Reads what [export] needs, then asks where to save the tables it makes
  /// that are not empty.
  Future<SaveOutcome?> _save(
    AppLocalizations l10n,
    Future<({String name, Map<String, ExportTable> tables})> Function(
      ExportBook book,
    )
    export,
  ) async {
    if (state.isLoading) return SaveOutcome.cancelled;
    final documents = ref.read(documentsProvider);
    final day = ref.read(clockProvider).toIso8601String().substring(0, 10);
    state = const AsyncLoading();
    try {
      final (:name, :tables) = await export(await _read(l10n));
      final files = {
        for (final MapEntry(key: name, value: table) in tables.entries)
          if (table.rows.isNotEmpty)
            '$name.csv': table.encode(decimalSeparator: l10n.decimalSeparator),
      };
      if (files.isEmpty) return null;
      final extension = files.length == 1 ? 'csv' : 'zip';
      return await documents.save('$name-$day.$extension', files);
    } finally {
      if (ref.mounted) state = const AsyncData(null);
    }
  }

  Future<ExportBook> _read(AppLocalizations l10n) async {
    // A file tells what is saved: never a change the phone still keeps.
    final transactions = ref.read(savedTransactionsRepositoryProvider);
    final accounts = ref.read(savedAccountsRepositoryProvider);
    final sharing = ref.read(sharingRepositoryProvider);
    final spaces = await ref.read(spacesRepositoryProvider).watchSpaces().first;
    return ExportBook(
      l10n,
      accounts: await accounts.watchAccounts().first,
      categories: {
        for (final category in await transactions.watchCategories().first)
          category.id: category,
      },
      spaces: {for (final space in spaces) space.id: space},
      people: {
        for (final space in spaces)
          for (final member in await sharing.watchMembers(space.id).first)
            member.userId: member.displayName,
      },
      parts: await transactions.watchParts().first,
    );
  }
}
