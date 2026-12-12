import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/accounts/data/bank_functions_data_source.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';

/// [BankLinkRepository] calling the bank Edge Functions.
class SupabaseBankLinkRepository implements BankLinkRepository {
  /// Creates the repository.
  new(this._functions);

  final BankFunctionsDataSource _functions;

  @override
  Future<Result<List<Institution>, Failure>> listInstitutions(String country) =>
      _guard(() async {
        final institutions = await _functions.listInstitutions(country);
        return [
          for (final dto in institutions)
            Institution(
              name: dto.name,
              country: dto.country,
              logoUrl: dto.logoUrl,
            ),
        ];
      });

  @override
  Future<Result<Uri, Failure>> startLink(
    Institution institution, {
    String? connectionId,
  }) => _guard(
    () async => Uri.parse(
      await _functions.startLink(
        name: institution.name,
        country: institution.country,
        connectionId: connectionId,
      ),
    ),
  );

  @override
  Future<Result<void, Failure>> completeLink({
    required String code,
    required String state,
  }) => _guard(() => _functions.completeLink(code: code, state: state));

  @override
  Future<Result<List<BankSyncOutcome>, Failure>> sync({String? connectionId}) =>
      _guard(() async {
        final outcomes = await _functions.sync(connectionId: connectionId);
        return [for (final outcome in outcomes) syncOutcomeFromWire(outcome)];
      });

  @override
  Future<Result<void, Failure>> unlink(String connectionId) =>
      _guard(() => _functions.unlink(connectionId));

  Future<Result<T, Failure>> _guard<T>(Future<T> Function() call) async {
    try {
      return Ok(await call());
    } on Object catch (error) {
      return Err(bankFailureFromError(error));
    }
  }
}

/// Maps a `bank-sync` outcome.
BankSyncOutcome syncOutcomeFromWire(String outcome) => switch (outcome) {
  'ok' => BankSyncOutcome.ok,
  'expired' => BankSyncOutcome.expired,
  'rate_limited' => BankSyncOutcome.rateLimited,
  _ => BankSyncOutcome.failed,
};

/// Maps an Edge Function error (`{"error": code}`) to a [Failure].
Failure bankFailureFromError(Object error) {
  if (error is FunctionsFetchException) return const NetworkFailure();
  if (error is! FunctionException) return failureFromError(error);
  final details = error.details;
  final code = details is Map ? details['error'] : null;
  return switch (code) {
    'rate_limited' => const BankRateLimitedFailure(),
    'unavailable' => const BankUnavailableFailure(),
    'session_expired' ||
    'consent_rejected' ||
    'invalid_state' => const BankConsentFailure(),
    'bank_not_configured' => const BankNotConfiguredFailure(),
    'unauthorized' => const UnauthorizedFailure(),
    'not_found' => const NotFoundFailure(),
    _ => UnexpectedFailure(error),
  };
}
