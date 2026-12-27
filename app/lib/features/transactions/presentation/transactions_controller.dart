import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'transactions_controller.g.dart';

/// Runs the transaction and category actions; errors carry a `Failure`.
@riverpod
class TransactionsController extends _$TransactionsController {
  @override
  FutureOr<void> build() {}

  /// Puts a transaction in a category and learns its label.
  Future<bool> setCategory(
    String transactionId,
    String categoryId, {
    required bool applyToPast,
  }) => _run(
    () => ref
        .read(transactionsRepositoryProvider)
        .setCategory(
          transactionId,
          categoryId,
          learn: true,
          applyToPast: applyToPast,
        ),
  );

  /// Splits a transaction.
  Future<bool> split(String transactionId, SplitDraft draft) =>
      _run(() => ref.read(splitTransactionProvider)(transactionId, draft));

  /// Creates a category; returns its id, or null when it failed.
  Future<String?> createCategory({
    required String spaceId,
    required String name,
    String? parentId,
    String? icon,
    String? color,
  }) async {
    Result<String, Failure>? result;
    await _run(
      () async => result = await ref
          .read(transactionsRepositoryProvider)
          .createCategory(
            spaceId: spaceId,
            name: name,
            parentId: parentId,
            icon: icon,
            color: color,
          ),
    );
    return result?.valueOrNull;
  }

  /// Copies a category into [spaceId].
  Future<bool> copyCategory(
    String categoryId, {
    required String spaceId,
  }) async {
    // The second of two quick taps would make a second copy.
    if (state.isLoading) return false;
    final l10n = ref.read(translationsProvider);
    return await _run(
      () => ref.read(copyCategoryProvider)(
        categoryId,
        spaceId: spaceId,
        name: (category) => categoryName(l10n, category),
      ),
    );
  }

  /// Renames a category and changes its icon and color.
  Future<bool> updateCategory(
    String categoryId, {
    required String? name,
    required String? icon,
    required String? color,
  }) => _run(
    () => ref
        .read(transactionsRepositoryProvider)
        .updateCategory(categoryId, name: name, icon: icon, color: color),
  );

  /// Hides or shows a category.
  Future<bool> setHidden(String categoryId, {required bool hidden}) => _run(
    () => ref
        .read(transactionsRepositoryProvider)
        .setCategoryHidden(categoryId, hidden: hidden),
  );

  /// Orders sibling categories.
  Future<bool> reorder(
    String spaceId,
    String? parentId,
    List<String> categoryIds,
  ) => _run(
    () => ref
        .read(transactionsRepositoryProvider)
        .reorderCategories(spaceId, parentId, categoryIds),
  );

  /// Deletes a created category.
  Future<bool> deleteCategory(String categoryId) => _run(
    () => ref.read(transactionsRepositoryProvider).deleteCategory(categoryId),
  );

  /// Adds a "label contains" rule.
  Future<bool> createRule(String spaceId, String fragment, String categoryId) =>
      _runRule(
        (transactions) =>
            transactions.createRule(spaceId, fragment, categoryId),
      );

  /// Deletes a rule.
  Future<bool> deleteRule(String ruleId) =>
      _runRule((transactions) => transactions.deleteRule(ruleId));

  /// The rules of a group are a common decision.
  Future<bool> _runRule<T>(
    Future<Result<T, Failure>> Function(TransactionsRepository transactions)
    action,
  ) async {
    final done = await _run(
      () => action(ref.read(transactionsRepositoryProvider)),
    );
    if (done && ref.mounted) refreshRequests(ref);
    return done;
  }

  Future<bool> _run<T>(Future<Result<T, Failure>> Function() action) async {
    // A last decision may arrive while the whole app closes.
    if (!ref.mounted) return false;
    final totals = ref.read(totalsRefresherProvider.notifier);
    state = const AsyncLoading();
    final result = await action();
    // What a category holds moves the budgets.
    if (result.isOk) totals.soon();
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
