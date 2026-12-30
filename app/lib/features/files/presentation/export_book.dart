import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/files/domain/entities/export_table.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';

/// What Zeni knows, as tables that say names where it has ids.
final class ExportBook {
  /// Creates the tables of a user who reads [_l10n].
  new(
    this._l10n, {
    required this.accounts,
    required this.categories,
    required this.spaces,
    required this.people,
    required this.parts,
  });

  final AppLocalizations _l10n;

  /// The accounts the user sees.
  final List<Account> accounts;

  /// The categories, by id.
  final Map<String, Category> categories;

  /// The spaces of the user, by id.
  final Map<String, Space> spaces;

  /// The names of their members, by user id.
  final Map<String, String> people;

  /// The parts of the transactions that have several, by transaction id.
  final Map<String, List<TransactionSplit>> parts;

  /// The accounts by name, with what tells apart those that have the same.
  late final Map<String, String> _accountNames = {
    for (final account in accounts)
      account.id:
          account.isCard ||
              accounts.where((other) => other.name == account.name).length == 1
          ? account.shownName
          : [
              account.name,
              ?account.institutionName,
              ?account.ibanEnd,
            ].join(' · '),
  };

  /// The [transactions], with a row for each part of those that are split:
  /// each category adds up.
  ExportTable transactions(Iterable<AccountTransaction> transactions) =>
      ExportTable(
        columns: _l10n.exportColumnsTransactions.split(', '),
        rows: [
          for (final transaction in transactions)
            if (parts[transaction.id] case final split?
                when transaction.isSplit)
              for (final (index, part) in split.indexed)
                _transaction(
                  transaction,
                  amount: part.amount,
                  categoryId: part.categoryId,
                  part: _l10n.exportPart(index + 1, split.length),
                )
            else
              _transaction(
                transaction,
                amount: transaction.amount,
                categoryId: transaction.categoryId,
              ),
        ],
      );

  List<Object?> _transaction(
    AccountTransaction transaction, {
    required Money amount,
    required String? categoryId,
    String? part,
  }) {
    final payer = people[transaction.paidBy];
    return [
      transaction.bookedAt,
      // The account of somebody else goes by their name.
      _accountNames[transaction.accountId] ?? payer,
      transaction.title,
      amount,
      amount.currency.code,
      ..._category(categoryId),
      part,
      if (transaction.isTransfer) _l10n.exportYes else null,
      _space(transaction.sharedSpaceId),
      if (transaction.isShared) payer else null,
      if (transaction.isPending)
        _l10n.transactionPending
      else
        _l10n.exportBooked,
      transaction.rawLabel,
      _space(transaction.spaceId),
    ];
  }

  /// The [accounts]; a payment card is none.
  ExportTable accountsTable() => ExportTable(
    columns: _l10n.exportColumnsAccounts.split(', '),
    rows: [
      for (final account in accounts.where((account) => !account.isCard))
        [
          account.name,
          account.kind.label(_l10n),
          account.institutionName,
          account.ibanMasked,
          account.balance,
          account.balance.currency.code,
          account.balanceAt?.toLocal(),
          _space(account.spaceId),
        ],
    ],
  );

  /// The budgets of a month.
  ExportTable budgets(Iterable<BudgetOverview> overviews) => ExportTable(
    columns: _l10n.exportColumnsBudgets.split(', '),
    rows: [
      for (final overview in overviews)
        for (final budget in [
          ?overview.totalBudget,
          ...overview.categoryBudgets,
        ])
          [
            if (budget.isTotal) ...[
              _l10n.budgetTotal,
              null,
            ] else
              ..._category(budget.categoryId),
            budget.amount,
            budget.carried,
            budget.spent,
            budget.remaining,
            budget.amount.currency.code,
            overview.month.key,
            _space(overview.spaceId),
          ],
    ],
  );

  /// The savings goals.
  ExportTable goals(Iterable<BudgetOverview> overviews) => ExportTable(
    columns: _l10n.exportColumnsGoals.split(', '),
    rows: [
      for (final overview in overviews)
        for (final goal in overview.goals)
          [
            goal.name ?? _l10n.savingsGoalTitle,
            goal.target,
            goal.saved,
            goal.target.currency.code,
            goal.dueOn,
            _space(overview.spaceId),
          ],
    ],
  );

  /// The regular payments, by space.
  ExportTable regular(Map<String, List<Provision>> provisions) => ExportTable(
    columns: _l10n.exportColumnsRegular.split(', '),
    rows: [
      for (final MapEntry(key: spaceId, value: provisions)
          in provisions.entries)
        for (final provision in provisions)
          [
            provision.name,
            provision.amount,
            provision.amount.currency.code,
            provision.dueDates.length,
            provision.upcoming?.dueOn,
            ..._category(provision.categoryId),
            provision.reserved,
            _space(spaceId),
          ],
    ],
  );

  /// The rules that sort the transactions.
  ExportTable rules(Iterable<CategorizationRule> rules) => ExportTable(
    columns: _l10n.exportColumnsRules.split(', '),
    rows: [
      for (final rule in rules)
        [
          rule.pattern,
          if (rule.matchKind == RuleMatchKind.exact) _l10n.exportYes else null,
          ..._category(rule.categoryId),
          _space(rule.spaceId),
        ],
    ],
  );

  /// What the members paid each other.
  ExportTable settlements(Iterable<Settlement> settlements) => ExportTable(
    columns: _l10n.exportColumnsSettlements.split(', '),
    rows: [
      for (final settlement in settlements)
        [
          settlement.createdAt.toLocal(),
          people[settlement.fromUser],
          people[settlement.toUser],
          settlement.amount,
          settlement.amount.currency.code,
          _space(settlement.spaceId),
        ],
    ],
  );

  /// The name of a category, then the one of its subcategory.
  List<String?> _category(String? id) {
    final category = categories[id];
    final parent = categories[category?.parentId];
    return [
      if (parent ?? category case final top?)
        categoryName(_l10n, top)
      else
        null,
      if (category != null && parent != null)
        categoryName(_l10n, category)
      else
        null,
    ];
  }

  String? _space(String? id) {
    final space = spaces[id];
    return space == null ? null : spaceLabel(_l10n, space);
  }
}
