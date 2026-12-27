import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';

/// How a transaction counts as spending in a space.
///
/// The totals shown always come from the server (`v_budget_flows`); these
/// rules, the same ones, only tell which transactions a total is made of
/// and on which day it grew.
@immutable
final class SpendingRules {
  /// Creates the rules of [spaceId].
  const new({
    required this.spaceId,
    required this.categories,
    this.splits = const {},
    this.provisioned = const {},
  });

  /// The space whose spending is counted.
  final String spaceId;

  /// The categories by id.
  final Map<String, Category> categories;

  /// The parts of the split and shared transactions, by transaction id.
  final Map<String, List<TransactionSplit>> splits;

  /// The transactions that pay a provision: its monthly shares count
  /// instead.
  final Set<String> provisioned;

  /// What [transaction] adds to the spending, in cents: negative for a
  /// refund, zero for income, savings and transfers. With [categoryId],
  /// only what it adds to this category and its subcategories.
  int spentCents(AccountTransaction transaction, {String? categoryId}) {
    if (provisioned.contains(transaction.id)) return 0;
    final parts = splits[transaction.id];
    if (parts == null || parts.isEmpty) {
      return _spent(
        transaction.categoryId,
        transaction.amount.cents,
        categoryId,
      );
    }
    return parts.fold(
      0,
      (sum, part) =>
          sum + _spent(part.categoryId, part.amount.cents, categoryId),
    );
  }

  /// What [transaction] adds to each category it is sorted in, in cents, by
  /// the same rules; empty when it is no spending.
  Map<String, int> spentByCategory(AccountTransaction transaction) {
    if (provisioned.contains(transaction.id)) return const {};
    final spent = <String, int>{};
    void add(String? id, int cents) {
      final counted = _spent(id, cents, null);
      if (counted != 0) spent[id!] = (spent[id] ?? 0) + counted;
    }

    final parts = splits[transaction.id];
    if (parts == null || parts.isEmpty) {
      add(transaction.categoryId, transaction.amount.cents);
    } else {
      for (final part in parts) {
        add(part.categoryId, part.amount.cents);
      }
    }
    return spent;
  }

  int _spent(String? id, int cents, String? wanted) {
    final category = categories[id];
    if (category == null || category.spaceId != spaceId) return 0;
    if (wanted != null &&
        category.id != wanted &&
        category.parentId != wanted) {
      return 0;
    }
    return switch (category.systemKind) {
      CategorySystemKind.income ||
      CategorySystemKind.savings ||
      CategorySystemKind.transfer => 0,
      // An unsorted credit counts as income.
      CategorySystemKind.uncategorized => cents < 0 ? -cents : 0,
      null => -cents,
    };
  }
}
