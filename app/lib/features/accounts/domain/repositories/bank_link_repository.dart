import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';

/// The server-side bank operations (Edge Functions): consent and sync.
abstract interface class BankLinkRepository {
  /// The banks of [country] that can be linked.
  Future<Result<List<Institution>, Failure>> listInstitutions(String country);

  /// Starts a consent at [institution]; returns the bank URL to open. With
  /// [connectionId], renews that connection's consent.
  Future<Result<Uri, Failure>> startLink(
    Institution institution, {
    String? connectionId,
  });

  /// Completes the consent with what the bank sent back.
  Future<Result<void, Failure>> completeLink({
    required String code,
    required String state,
  });

  /// Syncs the user's active connections, or only [connectionId].
  Future<Result<List<BankSyncOutcome>, Failure>> sync({String? connectionId});

  /// Removes a connection and its accounts, revoking the consent.
  Future<Result<void, Failure>> unlink(String connectionId);
}
