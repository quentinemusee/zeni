import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/notifications/domain/usecases/without_old_reminders.dart';

void main() {
  AppNotification notification(int day, NotificationEvent event) =>
      AppNotification(
        id: 'n$day',
        event: event,
        createdAt: DateTime(2026, 12, day),
        isRead: false,
      );
  BankExpiring expiring(String bank, {int day = 22}) => BankExpiring(
    connectionId: bank,
    institutionName: bank,
    expiresAt: DateTime(2026, 12, day),
  );

  test('only the last reminder of a bank stays', () {
    const subscription = NewSubscription(
      transactionId: 't1',
      label: 'NETFLIX',
      amount: Money.eur(-13_49),
    );
    final kept = withoutOldReminders([
      notification(18, expiring('alpes')),
      notification(17, subscription),
      notification(16, expiring('alpes')),
      notification(15, expiring('neo')),
      notification(14, subscription),
      // The link before the last one.
      notification(5, expiring('alpes', day: 6)),
    ]);

    expect(kept.map((n) => n.id), ['n18', 'n17', 'n15', 'n14', 'n5']);
  });
}
