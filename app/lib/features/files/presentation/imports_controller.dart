import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/files/data/files_data_providers.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';

part 'imports_controller.g.dart';

/// Brings files into the accounts and takes them back; the error of the state
/// is a [Failure].
@riverpod
class ImportsController extends _$ImportsController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Tells what [accountId] already has of [lines]. The page that asks tells
  /// itself why it failed.
  Future<Result<ImportPreview, Failure>> preview(
    String accountId,
    List<StatementLine> lines,
  ) => ref.read(importsRepositoryProvider).preview(accountId, lines);

  /// Adds what [draft] keeps to [accountId], and tells how many operations it
  /// made; `null` when it failed. The answer may be the only thing that got
  /// lost: before trying again, compare with the account once more, and give
  /// another [importId], as the server answers the same to the same one.
  Future<int?> importLines(
    String importId,
    String accountId,
    ImportDraft draft,
  ) async {
    final result = await _run(
      () => ref
          .read(importsRepositoryProvider)
          .importLines(importId, accountId, draft),
    );
    return result?.valueOrNull;
  }

  /// Takes the import [importId] back; true when done.
  Future<bool> undo(String importId) async {
    final result = await _run(
      () => ref.read(importsRepositoryProvider).undo(importId),
    );
    return result?.isOk ?? false;
  }

  /// Runs [action], then fetches everything again: the operations move the
  /// balances, the budgets and what there is to sort.
  Future<Result<T, Failure>?> _run<T>(
    Future<Result<T, Failure>> Function() action,
  ) async {
    if (state.isLoading) return null;
    final sync = ref.read(appSyncProvider.notifier);
    state = const AsyncLoading();
    final result = await action();
    if (result.isOk) await sync.refresh();
    if (ref.mounted) {
      state = switch (result) {
        Ok() => const AsyncData(null),
        Err(:final failure) => AsyncError(failure, StackTrace.current),
      };
    }
    return result;
  }
}
