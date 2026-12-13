import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';

/// The user's accounts, bank connections and net worth, read from the local
/// cache and refreshed from the server.
abstract interface class AccountsRepository {
  /// Emits the cached accounts each time they change.
  Stream<List<Account>> watchAccounts();

  /// Emits the cached bank connections each time they change.
  Stream<List<BankConnection>> watchConnections();

  /// Emits the cached net worth each time it changes.
  Stream<NetWorth> watchNetWorth(String spaceId);

  /// Fetches accounts, connections and net worth into the cache.
  Future<Result<void, Failure>> refresh();

  /// Creates a manual account in [spaceId]; returns its id.
  Future<Result<String, Failure>> createManualAccount({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? institutionName,
  });

  /// Updates a manual account.
  Future<Result<void, Failure>> updateManualAccount({
    required String accountId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? institutionName,
  });

  /// Deletes a manual account.
  Future<Result<void, Failure>> deleteManualAccount(String accountId);

  /// Changes the kind of any account, synced or manual.
  Future<Result<void, Failure>> setAccountKind(
    String accountId,
    AccountKind kind,
  );
}
