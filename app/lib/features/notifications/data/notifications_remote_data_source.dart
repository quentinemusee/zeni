import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/notifications/data/notifications_dtos.dart';

/// Reads and changes what the server tells the user; it only shows them
/// their own rows.
class NotificationsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// More than anyone reads; the server forgets them after 90 days.
  static const _inboxLimit = 300;

  /// The latest notifications.
  Future<List<NotificationDto>> fetchInbox() async {
    final rows = await _client
        .from('notifications')
        .select(NotificationDto.columns)
        .order('created_at', ascending: false)
        .limit(_inboxLimit);
    return rows.map(NotificationDto.fromJson).toList();
  }

  /// What is turned on; null while the server does not know about alerts:
  /// the app can be updated before it.
  Future<NotificationSettingsDto?> fetchSettings() async {
    try {
      // Every column: naming one that the server does not have would fail. In a
      // list: `maybeSingle` replaces the code of an error by its HTTP status.
      final rows = await _client
          .from('notification_settings')
          .select()
          .limit(1);
      return rows.map(NotificationSettingsDto.fromJson).firstOrNull;
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST205') return null;
      rethrow;
    }
  }

  /// The usual thresholds and those of the budgets that have their own.
  Future<List<AlertThresholdsDto>> fetchThresholds() async {
    final rows = await _client
        .from('alert_thresholds')
        .select(AlertThresholdsDto.columns);
    return rows.map(AlertThresholdsDto.fromJson).toList();
  }

  /// The spaces whose budgets stay silent.
  Future<List<String>> fetchMutedSpaces() async {
    final rows = await _client.from('space_alert_mutes').select('space_id');
    return [for (final row in rows) row['space_id'] as String];
  }

  /// Changes columns of `notification_settings`.
  Future<void> updateSettings(String userId, Map<String, Object?> changes) =>
      _client
          .from('notification_settings')
          .update(changes)
          .eq('user_id', userId);

  /// See `public.set_alert_thresholds`; a null budget changes the usual
  /// ones.
  Future<void> setThresholds(String? budgetId, List<int> percents) =>
      _client.rpc<void>(
        'set_alert_thresholds',
        params: {'p_budget_id': budgetId, 'p_percents': percents},
      );

  /// See `public.reset_alert_thresholds`.
  Future<void> resetThresholds(String budgetId) => _client.rpc<void>(
    'reset_alert_thresholds',
    params: {'p_budget_id': budgetId},
  );

  /// See `public.set_space_alerts`.
  Future<void> setSpaceAlerts(String spaceId, {required bool enabled}) =>
      _client.rpc<void>(
        'set_space_alerts',
        params: {'p_space_id': spaceId, 'p_enabled': enabled},
      );

  /// See `public.mark_notifications_read`.
  Future<void> markRead(DateTime until) => _client.rpc<void>(
    'mark_notifications_read',
    params: {'p_until': until.toUtc().toIso8601String()},
  );

  /// See `public.register_device`.
  Future<void> registerDevice(String address, String language) =>
      _client.rpc<void>(
        'register_device',
        params: {'p_token': address, 'p_locale': language},
      );

  /// See `public.unregister_device`.
  Future<void> unregisterDevice(String address) =>
      _client.rpc<void>('unregister_device', params: {'p_token': address});
}
