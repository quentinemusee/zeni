import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

part 'accounts_controller.g.dart';

/// Runs the accounts actions; errors carry a `Failure`.
@riverpod
class AccountsController extends _$AccountsController {
  @override
  FutureOr<void> build() {}

  /// Changes the kind of an account.
  Future<void> setKind(String accountId, AccountKind kind) =>
      _run<void>(() async {
        final repository = ref.read(accountsRepositoryProvider);
        final changed = await repository.setAccountKind(accountId, kind);
        if (changed case Err(:final failure)) return Err(failure);
        return await repository.refresh();
      });

  /// Deletes a manual account.
  Future<void> deleteManual(String accountId) => _run<void>(() async {
    final repository = ref.read(accountsRepositoryProvider);
    final deleted = await repository.deleteManualAccount(accountId);
    if (deleted case Err(:final failure)) return Err(failure);
    return await repository.refresh();
  });

  /// Removes a bank connection, with its accounts and their transactions.
  Future<void> unlink(String connectionId) async {
    final sync = ref.read(appSyncProvider.notifier);
    final unlinked = await _run(
      () => ref.read(unlinkBankProvider)(connectionId),
    );
    if (unlinked.isOk) await sync.refresh();
  }

  /// Creates a manual account, or updates [account]; returns its id once
  /// saved, and whether the server has it or the phone keeps it for later.
  /// Only a balance can be kept: the server takes nothing else late.
  Future<({String id, Made made})?> saveManual({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required Money balance,
    Account? account,
    String? institutionName,
  }) async {
    final save = ref.read(saveManualAccountProvider);
    Future<Result<String, Failure>> online() => save(
      spaceId: spaceId,
      accountId: account?.id,
      name: name,
      kind: kind,
      balance: balance,
      institutionName: institutionName,
    );
    final onlyBalance =
        account != null &&
        account.isManual &&
        name.trim() == account.name &&
        kind == account.kind &&
        (institutionName?.trim() ?? '') == (account.institutionName ?? '');
    if (!onlyBalance) {
      final saved = await _run(online);
      return switch (saved.valueOrNull) {
        null => null,
        final id => (id: id, made: const Made.saved()),
      };
    }
    final late = ref.read(lateChangesProvider.notifier);
    Made? made;
    await _run(() async {
      final result = await late.make(
        BalanceChange(
          accountId: account.id,
          balance: balance,
          seenCents: account.balance.cents,
          spaceId: account.spaceId,
          name: account.name,
        ),
        attempt: online,
      );
      made = result.valueOrNull;
      return result;
    }, totals: () => !(made?.isKept ?? false));
    return switch (made) {
      null => null,
      final made => (id: account.id, made: made),
    };
  }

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

  Future<Result<T, Failure>> _run<T>(
    Future<Result<T, Failure>> Function() action, {
    bool Function()? totals,
  }) async {
    final refresher = ref.read(totalsRefresherProvider.notifier);
    final spaces = ref.read(spacesRepositoryProvider);
    state = const AsyncLoading();
    final result = await action();
    // The balance of the space may have moved, once the server has it, and
    // its main currency with its current accounts. A failure stays silent:
    // the change itself was saved, and the next sync tells.
    if (result.isOk && (totals?.call() ?? true)) {
      await spaces.refresh();
      refresher.soon();
    }
    if (!ref.mounted) return result;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result;
  }
}
