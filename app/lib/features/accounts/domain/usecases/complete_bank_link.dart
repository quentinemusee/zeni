import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';

/// Completes a bank consent from the return link, then refreshes the cache.
final class CompleteBankLink {
  /// Creates the use case.
  const new(this._bankLink, this._accounts);

  final BankLinkRepository _bankLink;
  final AccountsRepository _accounts;

  /// Runs with the query parameters of the return link: the bank sends
  /// `error` instead of `code` when the user refuses or the consent fails.
  Future<Result<void, Failure>> call({
    String? code,
    String? state,
    String? error,
  }) async {
    if (error != null ||
        code == null ||
        code.isEmpty ||
        state == null ||
        state.isEmpty) {
      return const Err(BankConsentFailure());
    }
    final linked = await _bankLink.completeLink(code: code, state: state);
    if (linked case Err(:final failure)) return Err(failure);
    return await _accounts.refresh();
  }
}
