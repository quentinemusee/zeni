import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';

/// Syncs the banks, then refreshes the cache whatever happened.
///
/// Expired consents are not errors here: the accounts screen shows them with
/// a reconnect button.
final class SyncBanks {
  /// Creates the use case.
  const new(this._bankLink, this._accounts);

  final BankLinkRepository _bankLink;
  final AccountsRepository _accounts;

  /// Runs the sync.
  Future<Result<void, Failure>> call() async {
    final synced = await _bankLink.sync();
    final refreshed = await _accounts.refresh();
    switch (synced) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final outcomes):
        if (outcomes.contains(BankSyncOutcome.rateLimited)) {
          return const Err(BankRateLimitedFailure());
        }
        if (outcomes.contains(BankSyncOutcome.failed)) {
          return const Err(BankUnavailableFailure());
        }
    }
    return refreshed;
  }
}
