import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'transactions_controller.g.dart';

/// Runs the transaction and category actions; errors carry a `Failure`.
@riverpod
class TransactionsController extends _$TransactionsController {
  @override
  FutureOr<void> build() {}

  /// Refreshes the cache from the server, without calling the banks.
  Future<bool> refresh() =>
      _run(ref.read(transactionsRepositoryProvider).refresh);

  /// Syncs the banks, then refreshes the transactions.
  Future<bool> sync() => _run(
    () => ref.read(bankSyncsRunningProvider.notifier).track(() async {
      final synced = await ref.read(syncBanksProvider)();
      if (synced case Err(:final failure)) return Err<void, Failure>(failure);
      return await ref.read(transactionsRepositoryProvider).refresh();
    }),
  );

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

  /// Creates a category.
  Future<bool> createCategory({
    required String spaceId,
    required String name,
    String? parentId,
    String? icon,
    String? color,
  }) => _run(
    () => ref
        .read(transactionsRepositoryProvider)
        .createCategory(
          spaceId: spaceId,
          name: name,
          parentId: parentId,
          icon: icon,
          color: color,
        ),
  );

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
      _run(
        () => ref
            .read(transactionsRepositoryProvider)
            .createRule(spaceId, fragment, categoryId),
      );

  /// Deletes a rule.
  Future<bool> deleteRule(String ruleId) =>
      _run(() => ref.read(transactionsRepositoryProvider).deleteRule(ruleId));

  Future<bool> _run<T>(Future<Result<T, Failure>> Function() action) async {
    state = const AsyncLoading();
    final result = await action();
    if (!ref.mounted) return false;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
