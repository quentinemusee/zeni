import 'package:freezed_annotation/freezed_annotation.dart';

part 'notifications_dtos.freezed.dart';
part 'notifications_dtos.g.dart';

/// A `public.notifications` row.
@freezed
abstract class NotificationDto with _$NotificationDto {
  const factory({
    required String id,
    required String kind,
    required Map<String, Object?> payload,
    required DateTime createdAt,
    String? spaceId,
    DateTime? readAt,
  }) = _NotificationDto;

  factory fromJson(Map<String, Object?> json) =>
      _$NotificationDtoFromJson(json);

  /// The columns granted to the app.
  static const columns = 'id, space_id, kind, payload, created_at, read_at';
}

/// The `public.notification_settings` row of the user.
@freezed
abstract class NotificationSettingsDto with _$NotificationSettingsDto {
  const factory({
    required String userId,
    required bool discreet,
    required bool budgetAlerts,
    required bool consentReminders,
    required bool changeRequests,
    required bool appliedChanges,
    required bool newSubscriptions,
    int? largeExpenseCents,
  }) = _NotificationSettingsDto;

  factory fromJson(Map<String, Object?> json) =>
      _$NotificationSettingsDtoFromJson(json);

  /// The columns to read.
  static const columns =
      'user_id, discreet, budget_alerts, consent_reminders, change_requests, '
      'applied_changes, new_subscriptions, large_expense_cents';
}

/// A `public.alert_thresholds` row; without a budget, the usual ones.
@freezed
abstract class AlertThresholdsDto with _$AlertThresholdsDto {
  const factory({required List<int> percents, String? budgetId}) =
      _AlertThresholdsDto;

  factory fromJson(Map<String, Object?> json) =>
      _$AlertThresholdsDtoFromJson(json);

  /// The columns to read.
  static const columns = 'budget_id, percents';
}
