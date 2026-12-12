import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';

/// Removes a bank connection, then refreshes the cache.
final class UnlinkBank {
  /// Creates the use case.
  const new(this._bankLink, this._accounts);

  final BankLinkRepository _bankLink;
  final AccountsRepository _accounts;

  /// Removes [connectionId].
  Future<Result<void, Failure>> call(String connectionId) async {
    final unlinked = await _bankLink.unlink(connectionId);
    if (unlinked case Err(:final failure)) return Err(failure);
    return await _accounts.refresh();
  }
}
