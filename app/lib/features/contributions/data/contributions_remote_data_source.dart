import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/contributions/data/contributions_dtos.dart';

/// The contributions through Supabase: RLS and the RPCs decide what is
/// allowed.
class ContributionsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// Everything the server tells of the contributions of [spaceId], whose
  /// current budget month is [month]; `null` when it does not know about
  /// contributions yet.
  Future<ContributionsDto?> fetch(String spaceId, DateTime month) async {
    final space = {'p_space_id': spaceId};
    try {
      final plans = await _client
          .from('contribution_plans')
          .select(ContributionPlanDto.columns)
          .eq('space_id', spaceId)
          .order('valid_from', ascending: false);
      final (need, members, transfers) = await (
        _rows('contribution_need', {
          ...space,
          'p_month': BudgetsRemoteDataSource.formatDate(month),
        }),
        _rows('contribution_months', space),
        _rows('contribution_transfers', space),
      ).wait;
      return ContributionsDto(
        plans: plans.map(ContributionPlanDto.fromJson).toList(),
        need: need.map(NeedItemDto.fromJson).toList(),
        members: members.map(MemberContributionDto.fromJson).toList(),
        transfers: transfers.map(ContributionTransferDto.fromJson).toList(),
      );
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST205') return null;
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> _rows(
    String function,
    Map<String, Object?> params,
  ) async => (await _client.rpc<List<dynamic>>(
    function,
    params: params,
  )).cast<Map<String, Object?>>();

  /// Calls [function] with [params].
  Future<void> call(String function, Map<String, Object?> params) =>
      _client.rpc<void>(function, params: params);
}
