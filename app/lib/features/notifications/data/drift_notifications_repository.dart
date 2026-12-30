import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/streams.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';
import 'package:zeni/features/notifications/data/notifications_remote_data_source.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/notifications/domain/repositories/notifications_repository.dart';
import 'package:zeni/features/sharing/data/drift_sharing_repository.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';

/// [NotificationsRepository] backed by the drift cache and Supabase.
class DriftNotificationsRepository implements NotificationsRepository {
  /// Creates the repository.
  new(this._database, this._remote, {this._waiting});

  final AppDatabase _database;
  final NotificationsRemoteDataSource _remote;

  /// The changes kept on the phone: what the user saw without a connection
  /// shows as read. `null` to read what the server said.
  final Stream<List<WaitingChange>> Function()? _waiting;

  /// The last change on its way: the next one waits for it, or the server
  /// could get them in the wrong order.
  Future<void> _sending = Future.value();

  /// How many changes started or ended: settings fetched before one of them
  /// are out of date.
  int _changes = 0;

  /// The column of `public.notification_settings` that turns a kind on.
  static const Map<AlertKind, String> _columns = {
    AlertKind.budgets: 'budget_alerts',
    AlertKind.banks: 'consent_reminders',
    AlertKind.requests: 'change_requests',
    AlertKind.changes: 'applied_changes',
    AlertKind.subscriptions: 'new_subscriptions',
    AlertKind.contributions: 'contribution_reminders',
    AlertKind.months: 'monthly_summaries',
  };

  @override
  Stream<List<AppNotification>> watchInbox() {
    final saved =
        (_database.select(_database.notificationsTable)..orderBy([
              (table) => OrderingTerm.desc(table.createdAt),
              (table) => OrderingTerm.asc(table.id),
            ]))
            .watch()
            .map((rows) => [for (final row in rows) ?_notification(row)]);
    return switch (_waiting) {
      null => saved,
      final waiting => combineLatest(saved, waiting(), layOverInbox),
    };
  }

  static AppNotification? _notification(NotificationRow row) {
    final event = eventOf(
      row.kind,
      jsonDecode(row.payload) as Map<String, Object?>,
    );
    return event == null
        ? null
        : AppNotification(
            id: row.id,
            event: event,
            createdAt: row.createdAt,
            isRead: row.isRead,
            spaceId: row.spaceId,
          );
  }

  /// What a notification of the server tells; null for a [kind] or a
  /// [payload] this version of the app does not know.
  @visibleForTesting
  static NotificationEvent? eventOf(
    String kind,
    Map<String, Object?> payload,
  ) => switch ((kind, payload)) {
    (
      'budget_threshold',
      {
        'budget_id': final String budgetId,
        'percent': final int percent,
        'spent_cents': final int spent,
        'budgeted_cents': final int budgeted,
        'currency': final String currency,
        'month': final String month,
      },
    ) =>
      BudgetReached(
        budgetId: budgetId,
        categoryId: payload['category_id'] as String?,
        percent: percent,
        spent: _money(spent, currency),
        budgeted: _money(budgeted, currency),
        month: _month(month),
      ),
    (
      'consent_expiring',
      {
        'connection_id': final String connectionId,
        'institution_name': final String institutionName,
        'expires_at': final String expiresAt,
      },
    ) =>
      BankExpiring(
        connectionId: connectionId,
        institutionName: institutionName,
        expiresAt: DateTime.parse(expiresAt),
      ),
    (
      'change_request' || 'change_applied',
      {
        'request_id': final String requestId,
        'request_kind': final String requestKind,
      },
    ) =>
      switch (_requestKind(requestKind)) {
        final requestKind? => SpaceChange(
          requestId: requestId,
          kind: requestKind,
          isApplied: kind == 'change_applied',
          authorName: payload['author_name'] as String?,
        ),
        null => null,
      },
    (
      'large_expense',
      {
        'transaction_id': final String transactionId,
        'label': final String label,
        'amount_cents': final int amount,
        'currency': final String currency,
        'booked_on': final String bookedOn,
      },
    ) =>
      LargeExpense(
        transactionId: transactionId,
        label: label,
        amount: _money(amount, currency),
        bookedOn: DateTime.parse(bookedOn),
      ),
    (
      'new_subscription',
      {
        'transaction_id': final String transactionId,
        'label': final String label,
        'amount_cents': final int amount,
        'currency': final String currency,
      },
    ) =>
      NewSubscription(
        transactionId: transactionId,
        label: label,
        amount: _money(amount, currency),
      ),
    (
      'contribution_missing',
      {
        'due_on': final String dueOn,
        'expected_cents': final int expected,
        'received_cents': final int received,
        'currency': final String currency,
      },
    ) =>
      ContributionMissing(
        dueOn: DateTime.parse(dueOn),
        expected: _money(expected, currency),
        received: _money(received, currency),
      ),
    ('month_ended', {'month': final String month}) => MonthEnded(
      month: _month(month),
    ),
    _ => null,
  };

  static BudgetMonth _month(String key) {
    final DateTime(:year, :month) = DateTime.parse(key);
    return BudgetMonth(year, month);
  }

  static Money _money(int cents, String currency) =>
      Money(cents, Currency.fromCode(currency));

  static SpaceRequestKind? _requestKind(String name) => SpaceRequestKind.values
      .where((kind) => DriftSharingRepository.kindName(kind) == name)
      .firstOrNull;

  @override
  Stream<AlertSettings?> watchSettings() => _database
      .select(_database.alertSettingsTable)
      .watchSingleOrNull()
      .map((row) => row == null ? null : _settings(row));

  static AlertSettings _settings(AlertSettingsRow row) {
    final own = jsonDecode(row.ownThresholds) as Map<String, Object?>;
    final largeExpense = row.largeExpenseCents;
    return AlertSettings(
      kinds: _kinds(row.kinds),
      thresholds: _list(row.thresholds),
      ownThresholds: {
        for (final MapEntry(key: budgetId, value: percents) in own.entries)
          budgetId: (percents! as List<Object?>).cast(),
      },
      mutedSpaces: {..._list<String>(row.mutedSpaces)},
      largeExpense: largeExpense == null ? null : Money.eur(largeExpense),
      discreet: row.discreet,
      unsupported: _kinds(row.unsupported),
    );
  }

  static Set<AlertKind> _kinds(String json) {
    final names = _list<String>(json);
    return {
      for (final kind in AlertKind.values)
        if (names.contains(kind.name)) kind,
    };
  }

  static String _names(Set<AlertKind> kinds) =>
      jsonEncode([for (final kind in kinds) kind.name]);

  static List<T> _list<T>(String json) =>
      (jsonDecode(json) as List<Object?>).cast();

  Future<void> _write(String userId, AlertSettings settings) => _database
      .into(_database.alertSettingsTable)
      .insertOnConflictUpdate(
        AlertSettingsTableCompanion.insert(
          userId: userId,
          kinds: _names(settings.kinds),
          thresholds: jsonEncode(settings.thresholds),
          ownThresholds: jsonEncode(settings.ownThresholds),
          mutedSpaces: jsonEncode([...settings.mutedSpaces]),
          largeExpenseCents: Value(settings.largeExpense?.cents),
          discreet: settings.discreet,
          unsupported: _names(settings.unsupported),
        ),
      );

  @override
  Future<Result<void, Failure>> refresh() => guardRemote(() async {
    final changes = _changes;
    final settings = await _remote.fetchSettings();
    if (settings == null) return;
    final (inbox, thresholds, mutedSpaces) = await (
      _remote.fetchInbox(),
      _remote.fetchThresholds(),
      _remote.fetchMutedSpaces(),
    ).wait;
    final largeExpense = settings.largeExpenseCents;
    await _database.transaction(() async {
      await _database.delete(_database.notificationsTable).go();
      await _database.batch(
        (batch) => batch.insertAll(_database.notificationsTable, [
          for (final dto in inbox)
            NotificationsTableCompanion.insert(
              id: dto.id,
              spaceId: Value(dto.spaceId),
              kind: dto.kind,
              payload: jsonEncode(dto.payload),
              createdAt: dto.createdAt,
              isRead: dto.readAt != null,
            ),
        ]),
      );
      if (changes != _changes) return;
      await _write(
        settings.userId,
        AlertSettings(
          kinds: {
            if (settings.budgetAlerts) AlertKind.budgets,
            if (settings.consentReminders) AlertKind.banks,
            if (settings.changeRequests) AlertKind.requests,
            if (settings.appliedChanges) AlertKind.changes,
            if (settings.newSubscriptions) AlertKind.subscriptions,
            if (settings.contributionReminders ?? false)
              AlertKind.contributions,
            if (settings.monthlySummaries ?? false) AlertKind.months,
          },
          thresholds: [
            for (final dto in thresholds)
              if (dto.budgetId == null) ...dto.percents,
          ],
          ownThresholds: {
            for (final dto in thresholds) ?dto.budgetId: dto.percents,
          },
          mutedSpaces: {...mutedSpaces},
          largeExpense: largeExpense == null ? null : Money.eur(largeExpense),
          discreet: settings.discreet,
          unsupported: {
            if (settings.contributionReminders == null) AlertKind.contributions,
            if (settings.monthlySummaries == null) AlertKind.months,
          },
        ),
      );
    });
  });

  @override
  Future<Result<void, Failure>> markRead(DateTime until) =>
      guardRemote(() async {
        await _remote.markRead(until);
        final table = _database.notificationsTable;
        final unread = await (_database.select(
          table,
        )..where((row) => row.isRead.not())).get();
        // Compared here: SQLite would lose the microseconds.
        final seen = [
          for (final row in unread)
            if (!row.createdAt.isAfter(until)) row.id,
        ];
        await (_database.update(table)..where((row) => row.id.isIn(seen)))
            .write(const NotificationsTableCompanion(isRead: Value(true)));
      });

  @override
  Future<Result<void, Failure>> changeSettings(
    AlertSettings Function(AlertSettings settings) change,
  ) => guardRemote(() async {
    final select = _database.select(_database.alertSettingsTable);
    _changes++;
    final (userId, before) = await _database.transaction(() async {
      final row = await select.getSingle();
      final settings = _settings(row);
      await _write(row.userId, change(settings));
      return (row.userId, settings);
    });
    final sent = _sending.then((_) => _send(userId, before, change(before)));
    _sending = sent.catchError((Object _) {});
    try {
      await sent;
    } on Object {
      await _write(userId, before);
      rethrow;
    } finally {
      _changes++;
    }
    // Another change, refused meanwhile, may have taken this one back too.
    await _write(userId, change(_settings(await select.getSingle())));
  });

  @override
  Future<Result<void, Failure>> registerPhone(
    String address,
    String language,
  ) => guardRemote(() => _remote.registerDevice(address, language));

  @override
  Future<Result<void, Failure>> unregisterPhone(String address) =>
      guardRemote(() => _remote.unregisterDevice(address));

  /// Sends what differs between [before] and [after].
  Future<void> _send(
    String userId,
    AlertSettings before,
    AlertSettings after,
  ) async {
    final columns = {
      for (final MapEntry(key: kind, value: column) in _columns.entries)
        if (before.kinds.contains(kind) != after.kinds.contains(kind))
          column: after.kinds.contains(kind),
      if (before.largeExpense != after.largeExpense)
        'large_expense_cents': after.largeExpense?.cents,
      if (before.discreet != after.discreet) 'discreet': after.discreet,
    };
    if (columns.isNotEmpty) await _remote.updateSettings(userId, columns);
    if (!listEquals(before.thresholds, after.thresholds)) {
      await _remote.setThresholds(null, after.thresholds);
    }
    for (final budgetId in {
      ...before.ownThresholds.keys,
      ...after.ownThresholds.keys,
    }) {
      final own = after.ownThresholds[budgetId];
      if (own == null) {
        await _remote.resetThresholds(budgetId);
      } else if (!listEquals(before.ownThresholds[budgetId], own)) {
        await _remote.setThresholds(budgetId, own);
      }
    }
    for (final spaceId in before.mutedSpaces.union(after.mutedSpaces)) {
      final muted = after.mutedSpaces.contains(spaceId);
      if (before.mutedSpaces.contains(spaceId) != muted) {
        await _remote.setSpaceAlerts(spaceId, enabled: !muted);
      }
    }
  }
}
