import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/domain/usecases/identical_transactions.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'transactions_controller.g.dart';

/// Runs the transaction and category actions; errors carry a `Failure`.
@riverpod
class TransactionsController extends _$TransactionsController {
  @override
  FutureOr<void> build() {}

  /// Puts [transaction] in a category and learns its label; with
  /// [applyToPast], those that read alike follow. Tells whether the server
  /// has it or the phone keeps it for later, `null` when it failed.
  Future<Made?> setCategory(
    AccountTransaction transaction,
    String categoryId, {
    required bool applyToPast,
  }) async {
    // A last decision may arrive while the whole app closes.
    if (!ref.mounted) return null;
    final repository = ref.read(transactionsRepositoryProvider);
    Future<Result<void, Failure>> online() => repository.setCategory(
      transaction.id,
      categoryId,
      learn: true,
      applyToPast: applyToPast,
    );
    final category = ref.read(categoriesByIdProvider)[categoryId];
    // The cache cannot tell the personal part of a shared expense from the
    // others: it is only sorted with the server.
    if (transaction.isShared || category == null) {
      return await _run(online) ? const Made.saved() : null;
    }
    final also = applyToPast
        ? identicalTransactions(
            ref.read(transactionsProvider).value ?? const [],
            transaction.id,
          )
        : const <AccountTransaction>[];
    final seen = await _seen(transaction);
    if (!ref.mounted) return null;
    return await _make(
      SortChange(
        transactionId: transaction.id,
        categoryId: categoryId,
        applyToPast: applyToPast,
        also: [for (final twin in also) twin.id],
        seen: seen,
        spaceId: transaction.spaceId,
        label: transaction.title,
        amount: transaction.amount,
        categoryName: categoryName(ref.read(translationsProvider), category),
      ),
      online,
    );
  }

  /// Splits [transaction]. Tells whether the server has it or the phone
  /// keeps it for later, `null` when it failed.
  Future<Made?> split(AccountTransaction transaction, SplitDraft draft) async {
    if (!ref.mounted) return null;
    final split = ref.read(splitTransactionProvider);
    Future<Result<void, Failure>> online() => split(transaction.id, draft);
    if (!draft.isValid || transaction.isShared) {
      return await _run(online) ? const Made.saved() : null;
    }
    final seen = await _seen(transaction);
    if (!ref.mounted) return null;
    return await _make(
      SplitChange(
        transactionId: transaction.id,
        parts: [
          for (final part in draft.parts)
            (categoryId: part.categoryId!, cents: part.amount.cents),
        ],
        seen: seen,
        spaceId: transaction.spaceId,
        label: transaction.title,
        amount: transaction.amount,
      ),
      online,
    );
  }

  /// The parts of [transaction] as the screen shows them: the server keeps
  /// a choice made by hand since.
  Future<List<ChangePart>> _seen(AccountTransaction transaction) async {
    final category = transaction.categoryId;
    if (category != null) return [(categoryId: category, cents: null)];
    final parts = await ref
        .read(transactionsRepositoryProvider)
        .watchSplits(transaction.id)
        .first;
    return [
      for (final part in parts)
        (categoryId: part.categoryId, cents: part.amount.cents),
    ];
  }

  /// Makes [change]: [online] when the server answers, kept on the phone
  /// when it cannot be reached and takes such changes late.
  Future<Made?> _make(
    Change change,
    Future<Result<void, Failure>> Function() online,
  ) async {
    final late = ref.read(lateChangesProvider.notifier);
    Made? made;
    await _run(() async {
      final result = await late.make(change, attempt: online);
      made = result.valueOrNull;
      return result;
    }, totals: () => !(made?.isKept ?? false));
    return made;
  }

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

  /// Renames a category and changes its icon and color. With [moveTo], it
  /// first moves under that main category, or becomes one when `null`.
  Future<bool> updateCategory(
    String categoryId, {
    required String? name,
    required String? icon,
    required String? color,
    ({String? parentId})? moveTo,
  }) => _run(() async {
    final transactions = ref.read(transactionsRepositoryProvider);
    if (moveTo != null) {
      final moved = await transactions.moveCategory(
        categoryId,
        parentId: moveTo.parentId,
      );
      if (!moved.isOk) return moved;
    }
    return await transactions.updateCategory(
      categoryId,
      name: name,
      icon: icon,
      color: color,
    );
  });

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

  Future<bool> _run<T>(
    Future<Result<T, Failure>> Function() action, {
    bool Function()? totals,
  }) async {
    // A last decision may arrive while the whole app closes.
    if (!ref.mounted) return false;
    final refresher = ref.read(totalsRefresherProvider.notifier);
    state = const AsyncLoading();
    final result = await action();
    // What a category holds moves the budgets, once the server has it.
    if (result.isOk && (totals?.call() ?? true)) refresher.soon();
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
