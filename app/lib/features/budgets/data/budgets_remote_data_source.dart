import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/budgets/data/budgets_dtos.dart';

/// Calls the budget functions of the server; they only see what RLS shows
/// the user.
class BudgetsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The date format of the server (`YYYY-MM-DD`).
  static String formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<List<Map<String, dynamic>>> _rows(
    String function,
    String spaceId,
    DateTime month,
  ) async {
    final rows = await _client.rpc<List<dynamic>>(
      function,
      params: {'p_space_id': spaceId, 'p_month': formatDate(month)},
    );
    return rows.cast<Map<String, dynamic>>();
  }

  /// See `public.budget_month_bounds`; `null` when the space is not visible.
  Future<BudgetMonthBoundsDto?> fetchBounds(
    String spaceId,
    DateTime month,
  ) async {
    final rows = await _rows('budget_month_bounds', spaceId, month);
    return rows.isEmpty ? null : BudgetMonthBoundsDto.fromJson(rows.first);
  }

  /// See `public.month_summary`, without its line for the accounts whose
  /// currency is not known yet: it counts nothing.
  Future<List<MonthSummaryDto>> fetchSummaries(
    String spaceId,
    DateTime month,
  ) async => [
    for (final row in await _rows('month_summary', spaceId, month))
      if (row['currency'] != null) MonthSummaryDto.fromJson(row),
  ];

  /// See `public.month_summaries`: the same for each of the [months] budget
  /// months that end with the one of key [until], by month key. A server
  /// that does not have it yet is asked month by month.
  Future<Map<DateTime, List<MonthSummaryDto>>> fetchSummariesUntil(
    String spaceId,
    DateTime until, {
    required int months,
  }) async {
    final keys = [
      for (var back = months - 1; back >= 0; back--)
        DateTime(until.year, until.month - back),
    ];
    try {
      final rows = await _client.rpc<List<dynamic>>(
        'month_summaries',
        params: {
          'p_space_id': spaceId,
          'p_until': formatDate(until),
          'p_months': months,
        },
      );
      final byMonth = {for (final key in keys) key: <MonthSummaryDto>[]};
      for (final row in rows.cast<Map<String, dynamic>>()) {
        if (row['currency'] == null) continue;
        final month = DateTime.parse(row['month'] as String);
        byMonth[DateTime(month.year, month.month)]?.add(
          MonthSummaryDto.fromJson(row),
        );
      }
      return byMonth;
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      final summaries = await Future.wait([
        for (final key in keys) fetchSummaries(spaceId, key),
      ]);
      return Map.fromIterables(keys, summaries);
    }
  }

  /// See `public.budget_progress`.
  Future<List<BudgetProgressDto>> fetchBudgets(
    String spaceId,
    DateTime month,
  ) async => (await _rows(
    'budget_progress',
    spaceId,
    month,
  )).map(BudgetProgressDto.fromJson).toList();

  /// See `public.uncounted_spending`: what [month] spent in each currency
  /// other than the main one of the space. A server that does not have it
  /// yet tells nothing.
  Future<List<({String currency, int spentCents})>> fetchUncounted(
    String spaceId,
    DateTime month,
  ) async {
    try {
      return [
        for (final row in await _rows('uncounted_spending', spaceId, month))
          (
            currency: row['currency'] as String,
            spentCents: (row['spent_cents'] as num).toInt(),
          ),
      ];
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      return const [];
    }
  }

  /// See `public.savings_goal_progress`.
  Future<List<SavingsGoalProgressDto>> fetchGoals(
    String spaceId,
    DateTime month,
  ) async => (await _rows(
    'savings_goal_progress',
    spaceId,
    month,
  )).map(SavingsGoalProgressDto.fromJson).toList();

  /// See `public.set_budget`.
  Future<void> setBudget({
    required String spaceId,
    required String? categoryId,
    required int amountCents,
    required bool rollover,
  }) => _client.rpc<void>(
    'set_budget',
    params: {
      'p_space_id': spaceId,
      'p_category_id': categoryId,
      'p_amount_cents': amountCents,
      'p_rollover': rollover,
    },
  );

  /// See `public.delete_budget`.
  Future<void> deleteBudget(String budgetId) =>
      _client.rpc<void>('delete_budget', params: {'p_budget_id': budgetId});

  /// See `public.set_monthly_savings_goal`.
  Future<void> setMonthlySavingsGoal(String spaceId, int targetCents) =>
      _client.rpc<void>(
        'set_monthly_savings_goal',
        params: {'p_space_id': spaceId, 'p_target_cents': targetCents},
      );

  /// See `public.create_project`.
  Future<void> createProject({
    required String spaceId,
    required String name,
    required int targetCents,
    required DateTime dueOn,
    required String? accountId,
    required int savedCents,
  }) => _client.rpc<void>(
    'create_project',
    params: {
      'p_space_id': spaceId,
      'p_name': name,
      'p_target_cents': targetCents,
      'p_due_on': formatDate(dueOn),
      'p_account_id': accountId,
      'p_saved_cents': savedCents,
    },
  );

  /// See `public.update_project`.
  Future<void> updateProject({
    required String projectId,
    required String name,
    required int targetCents,
    required DateTime dueOn,
    required String? accountId,
    required int savedCents,
  }) => _client.rpc<void>(
    'update_project',
    params: {
      'p_project_id': projectId,
      'p_name': name,
      'p_target_cents': targetCents,
      'p_due_on': formatDate(dueOn),
      'p_account_id': accountId,
      'p_saved_cents': savedCents,
    },
  );

  /// See `public.delete_savings_goal`.
  Future<void> deleteSavingsGoal(String goalId) =>
      _client.rpc<void>('delete_savings_goal', params: {'p_goal_id': goalId});

  /// See `public.set_budget_month_start_day`.
  Future<void> setMonthStartDay(String spaceId, int day) => _client.rpc<void>(
    'set_budget_month_start_day',
    params: {'p_space_id': spaceId, 'p_day': day},
  );
}
