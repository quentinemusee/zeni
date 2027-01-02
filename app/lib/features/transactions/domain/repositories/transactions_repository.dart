import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';

/// Transactions, their categories and the categorization rules.
abstract interface class TransactionsRepository {
  /// The visible transactions, from the cache.
  Stream<List<AccountTransaction>> watchTransactions();

  /// The categories of the user's spaces, from the cache.
  Stream<List<Category>> watchCategories();

  /// The parts of a transaction, from the cache.
  Stream<List<TransactionSplit>> watchSplits(String transactionId);

  /// The parts of every split or shared transaction, by transaction id, from
  /// the cache.
  Stream<Map<String, List<TransactionSplit>>> watchParts();

  /// The categorization rules, from the cache.
  Stream<List<CategorizationRule>> watchRules();

  /// Fetches everything from the server into the cache.
  Future<Result<void, Failure>> refresh();

  /// Fetches the categories alone, for what only needs their names.
  Future<Result<void, Failure>> refreshCategories();

  /// Puts [transactionId] in [categoryId]. With [learn], the label becomes a
  /// rule; with [applyToPast], the identical transactions still sorted
  /// automatically follow. Returns how many of those changed.
  Future<Result<int, Failure>> setCategory(
    String transactionId,
    String categoryId, {
    required bool learn,
    required bool applyToPast,
  });

  /// Splits [transactionId] into [parts] (category id and amount in cents).
  Future<Result<void, Failure>> split(
    String transactionId,
    List<({String categoryId, int cents})> parts,
  );

  /// Creates a category (a subcategory when [parentId] is set); returns its
  /// id.
  Future<Result<String, Failure>> createCategory({
    required String spaceId,
    required String name,
    String? parentId,
    String? icon,
    String? color,
  });

  /// Adds to a space what it lacks to have a category of another one.
  Future<Result<void, Failure>> copyCategory(CategoryCopy copy);

  /// Renames a category (`null` restores the default name) and changes its
  /// icon and color.
  Future<Result<void, Failure>> updateCategory(
    String categoryId, {
    required String? name,
    required String? icon,
    required String? color,
  });

  /// Makes a category a subcategory of [parentId], or a main one when it is
  /// `null`.
  Future<Result<void, Failure>> moveCategory(
    String categoryId, {
    required String? parentId,
  });

  /// Hides or shows a category.
  Future<Result<void, Failure>> setCategoryHidden(
    String categoryId, {
    required bool hidden,
  });

  /// Orders the siblings of [parentId] (`null`: the top level).
  Future<Result<void, Failure>> reorderCategories(
    String spaceId,
    String? parentId,
    List<String> categoryIds,
  );

  /// Deletes a created category.
  Future<Result<void, Failure>> deleteCategory(String categoryId);

  /// Adds a "label contains [fragment]" rule.
  Future<Result<void, Failure>> createRule(
    String spaceId,
    String fragment,
    String categoryId,
  );

  /// Deletes a rule.
  Future<Result<void, Failure>> deleteRule(String ruleId);
}
