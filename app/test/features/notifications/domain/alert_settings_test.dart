import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';

void main() {
  const settings = AlertSettings(
    kinds: {AlertKind.budgets, AlertKind.banks},
    thresholds: [80, 100],
    ownThresholds: {
      'food': [50],
    },
    mutedSpaces: {'home'},
    largeExpense: Money.eur(500_00),
  );

  test('reads the percentages people type', () {
    expect(AlertSettings.parsePercent('80'), 80);
    expect(AlertSettings.parsePercent(' 120 % '), 120);
    expect(AlertSettings.parsePercent('7%'), 7);
    expect(AlertSettings.parsePercent('999'), 999);
    for (final text in ['', '0', '000 %', '1000', '12,5', '-5', 'half', '%']) {
      expect(AlertSettings.parsePercent(text), isNull, reason: text);
    }
  });

  test('a budget follows the usual thresholds until it has its own', () {
    expect(settings.thresholdsOf('food'), [50]);
    expect(settings.thresholdsOf('rent'), [80, 100]);

    final usual = settings.withThreshold(90, on: true);
    expect(usual.thresholds, [80, 90, 100]);
    expect(usual.thresholdsOf('rent'), [80, 90, 100]);
    expect(usual.thresholdsOf('food'), [50]);
    expect(usual.withThreshold(90, on: true).thresholds, [80, 90, 100]);
    expect(usual.withThreshold(80, on: false).thresholds, [90, 100]);

    // Its own start from the usual ones.
    final own = settings.withThreshold(80, on: false, budgetId: 'rent');
    expect(own.thresholds, [80, 100]);
    expect(own.thresholdsOf('rent'), [100]);
    final none = own.withThreshold(100, on: false, budgetId: 'rent');
    expect(none.thresholdsOf('rent'), isEmpty);
    expect(none.withUsualThresholds('rent').ownThresholds, {
      'food': [50],
    });
  });

  test('changes one thing at a time', () {
    final banksOff = settings.withKind(AlertKind.banks, on: false);
    expect(banksOff.kinds, {AlertKind.budgets});
    expect(banksOff.withKind(AlertKind.banks, on: true).kinds, settings.kinds);
    expect(banksOff.thresholds, settings.thresholds);
    expect(banksOff.ownThresholds, settings.ownThresholds);
    expect(banksOff.mutedSpaces, settings.mutedSpaces);
    expect(banksOff.largeExpense, settings.largeExpense);
    expect(banksOff.discreet, isFalse);

    expect(settings.withBudgetsOf('home', on: true).mutedSpaces, isEmpty);
    expect(settings.withBudgetsOf('trip', on: false).mutedSpaces, {
      'home',
      'trip',
    });
    expect(settings.withLargeExpense(null).largeExpense, isNull);
    expect(
      settings.withLargeExpense(const Money.eur(100_00)).largeExpense,
      const Money.eur(100_00),
    );
    expect(settings.withDiscretion(on: true).discreet, isTrue);
    // The first settings are still what they were.
    expect(settings.kinds, {AlertKind.budgets, AlertKind.banks});
  });

  test('what the server does not know is not turned off', () {
    const older = AlertSettings(
      kinds: {AlertKind.budgets},
      thresholds: [80, 100],
      unsupported: {AlertKind.months},
    );
    expect(older.tells(AlertKind.budgets), isTrue);
    expect(older.tells(AlertKind.months), isTrue);
    expect(older.tells(AlertKind.banks), isFalse);
    // Nothing the user changes teaches it.
    final changed = older
        .withKind(AlertKind.banks, on: true)
        .withDiscretion(on: true)
        .withLargeExpense(null);
    expect(changed.unsupported, {AlertKind.months});
    expect(settings.unsupported, isEmpty);
  });

  test('a budget is over once more is spent than planned', () {
    BudgetReached reached(int spent, int budgeted) => BudgetReached(
      budgetId: 'food',
      percent: 100,
      spent: Money.eur(spent),
      budgeted: Money.eur(budgeted),
      month: BudgetMonth(2026, 12),
    );
    expect(reached(99_99, 100_00).isOver, isFalse);
    expect(reached(100_00, 100_00).isOver, isFalse);
    expect(reached(100_01, 100_00).isOver, isTrue);
    expect(reached(1, -20_00).isOver, isTrue);
  });

  test('tells what happened, where and when', () {
    final at = DateTime(2026, 12, 16, 8);
    final events = <NotificationEvent>[
      BankExpiring(connectionId: 'c', institutionName: 'Bank', expiresAt: at),
      const SpaceChange(
        requestId: 'r',
        kind: SpaceRequestKind.budget,
        isApplied: true,
        authorName: 'Alex',
      ),
      LargeExpense(
        transactionId: 't',
        label: 'Rent',
        amount: const Money.eur(-780_00),
        bookedOn: at,
      ),
      const NewSubscription(
        transactionId: 't',
        label: 'Films',
        amount: Money.eur(-13_49),
      ),
      MonthEnded(month: BudgetMonth(2026, 11)),
    ];
    for (final event in events) {
      final notification = AppNotification(
        id: 'n',
        event: event,
        createdAt: at,
        isRead: false,
        spaceId: 'home',
      );
      expect(notification.event, same(event));
      expect(notification.createdAt, at);
      expect(notification.isRead, isFalse);
      expect(notification.spaceId, 'home');
    }
  });
}
