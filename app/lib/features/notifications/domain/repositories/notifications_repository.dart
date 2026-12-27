import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';

/// What the server noticed, and what the user wants to be told.
abstract interface class NotificationsRepository {
  /// The cached notifications of the last 90 days, newest first.
  Stream<List<AppNotification>> watchInbox();

  /// The cached settings; null until the server gives them.
  Stream<AlertSettings?> watchSettings();

  /// Fetches the notifications and the settings.
  Future<Result<void, Failure>> refresh();

  /// Marks as read what was created up to [until], what the user saw, and
  /// not what came since.
  Future<Result<void, Failure>> markRead(DateTime until);

  /// Changes the settings: they show at once, and come back as they were
  /// when the server refuses.
  Future<Result<void, Failure>> changeSettings(
    AlertSettings Function(AlertSettings settings) change,
  );

  /// Has the notifications also sent to a phone, in [language]; [address] is
  /// where it receives them.
  Future<Result<void, Failure>> registerPhone(String address, String language);

  /// Stops sending them to the phone behind [address].
  Future<Result<void, Failure>> unregisterPhone(String address);
}
