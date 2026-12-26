import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';

part 'accounts_controller.g.dart';

/// Runs the accounts actions; errors carry a `Failure`.
@riverpod
class AccountsController extends _$AccountsController {
  @override
  FutureOr<void> build() {}

  /// Changes the kind of an account.
  Future<void> setKind(String accountId, AccountKind kind) => _run(() async {
    final repository = ref.read(accountsRepositoryProvider);
    final changed = await repository.setAccountKind(accountId, kind);
    if (changed case Err(:final failure)) return Err(failure);
    return await repository.refresh();
  });

  /// Deletes a manual account; true when done.
  Future<bool> deleteManual(String accountId) => _run(() async {
    final repository = ref.read(accountsRepositoryProvider);
    final deleted = await repository.deleteManualAccount(accountId);
    if (deleted case Err(:final failure)) return Err(failure);
    return await repository.refresh();
  });

  /// Removes a bank connection, with its accounts and their transactions;
  /// true when done.
  Future<bool> unlink(String connectionId) async {
    final sync = ref.read(appSyncProvider.notifier);
    final unlinked = await _run(
      () => ref.read(unlinkBankProvider)(connectionId),
    );
    if (unlinked) await sync.refresh();
    return unlinked;
  }

  /// Creates or updates a manual account; true when saved.
  Future<bool> saveManual({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? accountId,
    String? institutionName,
  }) => _run(
    () => ref.read(saveManualAccountProvider)(
      spaceId: spaceId,
      accountId: accountId,
      name: name,
      kind: kind,
      balance: balance,
      institutionName: institutionName,
    ),
  );

  /// Starts a consent; returns the bank URL to open, or null on error.
  Future<Uri?> startLink(
    Institution institution, {
    String? connectionId,
  }) async {
    state = const AsyncLoading();
    final result = await ref
        .read(bankLinkRepositoryProvider)
        .startLink(institution, connectionId: connectionId);
    if (!ref.mounted) return null;
    switch (result) {
      case Ok(:final value):
        state = const AsyncData(null);
        return value;
      case Err(:final failure):
        state = AsyncError(failure, StackTrace.current);
        return null;
    }
  }

  Future<bool> _run(Future<Result<void, Failure>> Function() action) async {
    final totals = ref.read(totalsRefresherProvider.notifier);
    state = const AsyncLoading();
    final result = await action();
    // The balance of the space may have moved.
    if (result.isOk) totals.soon();
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
