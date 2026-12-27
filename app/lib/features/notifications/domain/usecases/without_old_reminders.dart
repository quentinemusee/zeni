import 'package:zeni/features/notifications/domain/entities/app_notification.dart';

/// Leaves out of [newestFirst] the reminders repeated since: the server
/// tells every day that the access to a bank ends, the last one is enough.
List<AppNotification> withoutOldReminders(List<AppNotification> newestFirst) {
  final reminded = <(String, DateTime)>{};
  return [
    for (final notification in newestFirst)
      if (switch (notification.event) {
        BankExpiring(:final connectionId, :final expiresAt) => reminded.add((
          connectionId,
          expiresAt,
        )),
        _ => true,
      })
        notification,
  ];
}
