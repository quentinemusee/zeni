import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';
import 'package:zeni/features/accounts/domain/usecases/complete_bank_link.dart';
import 'package:zeni/features/accounts/domain/usecases/save_manual_account.dart';
import 'package:zeni/features/accounts/domain/usecases/sync_banks.dart';
import 'package:zeni/features/accounts/domain/usecases/unlink_bank.dart';

import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'accounts_providers.g.dart';

/// The accounts the current space shows, from the cache: its own, and the
/// personal accounts its members made visible there; payment cards are left
/// out.
@riverpod
Stream<List<Account>> accounts(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final visibilities =
      ref.watch(accountVisibilitiesProvider).value ??
      const <AccountVisibilityKey, AccountVisibility>{};
  return ref
      .watch(accountsRepositoryProvider)
      .watchAccounts()
      .map(
        (accounts) => [
          if (space != null)
            for (final account in accounts)
              if (!account.isCard &&
                  accountShownIn(
                    accountId: account.id,
                    accountSpaceId: account.spaceId,
                    spaceId: space.id,
                    visibilities: visibilities,
                  ))
                account,
        ],
      );
}

/// The user's bank connections, from the cache.
@riverpod
Stream<List<BankConnection>> bankConnections(Ref ref) =>
    ref.watch(accountsRepositoryProvider).watchConnections();

/// The net worth, from the cache.
@riverpod
Stream<NetWorth> netWorth(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  return space == null
      ? Stream.value(const NetWorth([]))
      : ref.watch(accountsRepositoryProvider).watchNetWorth(space.id);
}

/// Never retries automatically: the user retries from the error screen.
Duration? _noRetry(int retryCount, Object error) => null;

/// The French banks that can be linked; the error is a `Failure`.
@Riverpod(retry: _noRetry)
Future<List<Institution>> institutions(Ref ref) async {
  final result = await ref
      .watch(bankLinkRepositoryProvider)
      .listInstitutions('FR');
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
}

/// The current time, overridable in tests.
@riverpod
DateTime clock(Ref ref) => DateTime.now();

@riverpod
CompleteBankLink completeBankLink(Ref ref) => CompleteBankLink(
  ref.watch(bankLinkRepositoryProvider),
  ref.watch(accountsRepositoryProvider),
);

@riverpod
SyncBanks syncBanks(Ref ref) => SyncBanks(
  ref.watch(bankLinkRepositoryProvider),
  ref.watch(accountsRepositoryProvider),
);

@riverpod
UnlinkBank unlinkBank(Ref ref) => UnlinkBank(
  ref.watch(bankLinkRepositoryProvider),
  ref.watch(accountsRepositoryProvider),
);

@riverpod
SaveManualAccount saveManualAccount(Ref ref) =>
    SaveManualAccount(ref.watch(accountsRepositoryProvider));
