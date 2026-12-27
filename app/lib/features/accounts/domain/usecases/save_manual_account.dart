import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';

/// Creates or updates a manual account, then refreshes the cache (the net
/// worth is computed by the server).
final class SaveManualAccount {
  /// Creates the use case.
  const new(this._accounts);

  final AccountsRepository _accounts;

  /// Creates an account in [spaceId] when [accountId] is null, else updates
  /// [accountId]; returns the id of the account.
  Future<Result<String, Failure>> call({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? accountId,
    String? institutionName,
  }) async {
    final institution = institutionName?.trim();
    final saved = accountId == null
        ? await _accounts.createManualAccount(
            spaceId: spaceId,
            name: name.trim(),
            kind: kind,
            balance: balance,
            institutionName: institution,
          )
        : (await _accounts.updateManualAccount(
            accountId: accountId,
            name: name.trim(),
            kind: kind,
            balance: balance,
            institutionName: institution,
          )).map((_) => accountId);
    if (!saved.isOk) return saved;
    final refreshed = await _accounts.refresh();
    return switch (refreshed) {
      Ok() => saved,
      Err(:final failure) => Err(failure),
    };
  }
}
