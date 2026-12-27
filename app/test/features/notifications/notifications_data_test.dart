import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/notifications/data/drift_notifications_repository.dart';
import 'package:zeni/features/notifications/data/notifications_dtos.dart';
import 'package:zeni/features/notifications/data/notifications_remote_data_source.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';

class MockNotificationsRemote extends Mock
    implements NotificationsRemoteDataSource;

void main() {
  late AppDatabase database;
  late MockNotificationsRemote remote;
  late DriftNotificationsRepository repository;

  const settings = NotificationSettingsDto(
    userId: 'u1',
    discreet: false,
    budgetAlerts: true,
    consentReminders: true,
    changeRequests: false,
    appliedChanges: true,
    newSubscriptions: true,
    contributionReminders: true,
    monthlySummaries: true,
    largeExpenseCents: 50000,
  );

  NotificationDto subscription(String id, String createdAt, {bool? read}) =>
      NotificationDto(
        id: id,
        kind: 'new_subscription',
        payload: const {
          'transaction_id': 't1',
          'label': 'FILMS',
          'amount_cents': -1349,
          'currency': 'EUR',
        },
        createdAt: DateTime.parse(createdAt),
        readAt: read ?? false ? DateTime.parse(createdAt) : null,
      );

  void answer({
    List<NotificationDto> inbox = const [],
    NotificationSettingsDto? settings = settings,
  }) {
    when(remote.fetchSettings).thenAnswer((_) async => settings);
    when(remote.fetchInbox).thenAnswer((_) async => inbox);
    when(remote.fetchThresholds).thenAnswer(
      (_) async => const [
        AlertThresholdsDto(percents: [80, 100]),
        AlertThresholdsDto(budgetId: 'food', percents: [50]),
      ],
    );
    when(remote.fetchMutedSpaces).thenAnswer((_) async => ['home']);
  }

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = MockNotificationsRemote();
    repository = DriftNotificationsRepository(database, remote);
    answer();
  });
  tearDown(() => database.close());

  Future<AlertSettings> cached() async =>
      (await repository.watchSettings().first)!;

  Future<List<(String, bool)>> inbox() async => [
    for (final notification in await repository.watchInbox().first)
      (notification.id, notification.isRead),
  ];

  group('a payload', () {
    NotificationEvent? read(String kind, Map<String, Object?> payload) =>
        DriftNotificationsRepository.eventOf(kind, payload);

    test('of each kind is read', () {
      final budget = read('budget_threshold', {
        'budget_id': 'b1',
        'category_id': 'c1',
        'percent': 80,
        'spent_cents': 8100,
        'budgeted_cents': 10000,
        'currency': 'EUR',
        'month': '2026-12-01',
      });
      expect(
        budget,
        isA<BudgetReached>()
            .having((e) => e.budgetId, 'budget', 'b1')
            .having((e) => e.categoryId, 'category', 'c1')
            .having((e) => e.percent, 'percent', 80)
            .having((e) => e.spent, 'spent', const Money.eur(8100))
            .having((e) => e.budgeted, 'budgeted', const Money.eur(10000))
            .having((e) => e.month, 'month', BudgetMonth(2026, 12)),
      );
      expect(
        read('consent_expiring', {
          'connection_id': 'k1',
          'institution_name': 'Banque',
          'expires_at': '2026-12-21T09:00:00+00:00',
          'days_left': 5,
        }),
        isA<BankExpiring>()
            .having((e) => e.connectionId, 'connection', 'k1')
            .having((e) => e.institutionName, 'bank', 'Banque')
            .having((e) => e.expiresAt, 'end', DateTime.utc(2026, 12, 21, 9)),
      );
      for (final (kind, isApplied) in [
        ('change_request', false),
        ('change_applied', true),
      ]) {
        expect(
          read(kind, {
            'request_id': 'r1',
            'request_kind': 'expense_split',
            'author_name': null,
          }),
          isA<SpaceChange>()
              .having((e) => e.requestId, 'request', 'r1')
              .having((e) => e.kind, 'kind', SpaceRequestKind.expenseSplit)
              .having((e) => e.isApplied, 'applied', isApplied)
              .having((e) => e.authorName, 'author', isNull),
        );
      }
      expect(
        read('large_expense', {
          'transaction_id': 't1',
          'account_id': 'a1',
          'label': 'LOYER',
          'amount_cents': -78000,
          'currency': 'EUR',
          'booked_on': '2026-12-05',
        }),
        isA<LargeExpense>()
            .having((e) => e.transactionId, 'transaction', 't1')
            .having((e) => e.label, 'label', 'LOYER')
            .having((e) => e.amount, 'amount', const Money.eur(-78000))
            .having((e) => e.bookedOn, 'day', DateTime(2026, 12, 5)),
      );
      expect(
        read('new_subscription', {
          'transaction_id': 't2',
          'label': 'FILMS',
          'amount_cents': -1349,
          'currency': 'EUR',
        }),
        isA<NewSubscription>()
            .having((e) => e.transactionId, 'transaction', 't2')
            .having((e) => e.label, 'label', 'FILMS')
            .having((e) => e.amount, 'amount', const Money.eur(-1349)),
      );
      expect(
        read('contribution_missing', {
          'month': '2026-12-01',
          'due_on': '2026-12-05',
          'expected_cents': 60000,
          'received_cents': 20000,
          'currency': 'EUR',
        }),
        isA<ContributionMissing>()
            .having((e) => e.dueOn, 'day', DateTime(2026, 12, 5))
            .having((e) => e.expected, 'expected', const Money.eur(60000))
            .having((e) => e.received, 'received', const Money.eur(20000)),
      );
      expect(
        read('month_ended', {
          'month': '2026-12-01',
          'currency': 'EUR',
          'income_cents': 245000,
          'spent_cents': 184235,
        }),
        isA<MonthEnded>().having(
          (e) => e.month,
          'month',
          BudgetMonth(2026, 12),
        ),
      );
    });

    test('of a later version of the server is skipped', () {
      expect(read('monthly_recap', const {}), isNull);
      expect(read('budget_threshold', const {'budget_id': 'b1'}), isNull);
      expect(
        read('change_applied', const {
          'request_id': 'r1',
          'request_kind': 'something_new',
          'author_name': 'Alex',
        }),
        isNull,
      );
    });
  });

  group('refresh', () {
    test('keeps the inbox and the settings of the server', () async {
      answer(
        inbox: [
          subscription('old', '2026-12-14T04:00:00.5Z', read: true),
          subscription('new', '2026-12-16T04:00:00Z'),
          NotificationDto(
            id: 'unknown',
            kind: 'monthly_recap',
            payload: const {},
            createdAt: DateTime.utc(2026, 12, 15),
          ),
        ],
      );
      expect(await repository.watchSettings().first, isNull);
      expect((await repository.refresh()).isOk, isTrue);

      expect(await inbox(), [('new', false), ('old', true)]);
      final settings = await cached();
      expect(settings.kinds, {
        AlertKind.budgets,
        AlertKind.banks,
        AlertKind.changes,
        AlertKind.subscriptions,
        AlertKind.contributions,
        AlertKind.months,
      });
      expect(settings.unsupported, isEmpty);
      expect(settings.thresholds, [80, 100]);
      expect(settings.ownThresholds, {
        'food': [50],
      });
      expect(settings.mutedSpaces, {'home'});
      expect(settings.largeExpense, const Money.eur(50000));
      expect(settings.discreet, isFalse);

      // What the server forgot goes too.
      answer(inbox: [subscription('new', '2026-12-16T04:00:00Z')]);
      await repository.refresh();
      expect(await inbox(), [('new', false)]);
    });

    test('does without what an older server does not tell', () async {
      answer(
        settings: NotificationSettingsDto.fromJson(
          settings.toJson()..remove('monthly_summaries'),
        ),
      );
      await repository.refresh();

      final told = await cached();
      expect(told.kinds, contains(AlertKind.contributions));
      expect(told.kinds, isNot(contains(AlertKind.months)));
      expect(told.unsupported, {AlertKind.months});

      // The server is updated.
      answer();
      await repository.refresh();
      expect((await cached()).unsupported, isEmpty);
      expect((await cached()).kinds, contains(AlertKind.months));
    });

    test('has nothing to tell while the server knows no alert', () async {
      answer(settings: null);
      expect((await repository.refresh()).isOk, isTrue);
      expect(await repository.watchSettings().first, isNull);
      verifyNever(remote.fetchInbox);
    });

    test('fails without losing anything', () async {
      answer(inbox: [subscription('new', '2026-12-16T04:00:00Z')]);
      await repository.refresh();
      when(remote.fetchInbox).thenThrow(ClientExceptionStub());
      expect((await repository.refresh()).isOk, isFalse);
      expect(await inbox(), [('new', false)]);
    });
  });

  group('marking as read', () {
    test('stops at what the user saw, to the microsecond', () async {
      answer(
        inbox: [
          subscription('seen', '2026-12-16T04:00:00.123456Z'),
          subscription('just after', '2026-12-16T04:00:00.123457Z'),
        ],
      );
      when(() => remote.markRead(any())).thenAnswer((_) async {});
      await repository.refresh();
      final seen = (await repository.watchInbox().first).last;
      expect((await repository.markRead(seen.createdAt)).isOk, isTrue);
      expect(await inbox(), [('just after', false), ('seen', true)]);
      final until =
          verify(() => remote.markRead(captureAny())).captured.single
              as DateTime;
      expect(until.toUtc(), DateTime.utc(2026, 12, 16, 4, 0, 0, 123, 456));
    });

    test('waits for the server', () async {
      answer(inbox: [subscription('new', '2026-12-16T04:00:00Z')]);
      when(() => remote.markRead(any())).thenThrow(ClientExceptionStub());
      await repository.refresh();
      final result = await repository.markRead(DateTime(2027));
      expect(result.isOk, isFalse);
      expect(await inbox(), [('new', false)]);
    });
  });

  group('changing the settings', () {
    setUp(() async {
      when(() => remote.updateSettings(any(), any())).thenAnswer((_) async {});
      when(() => remote.setThresholds(any(), any())).thenAnswer((_) async {});
      when(() => remote.resetThresholds(any())).thenAnswer((_) async {});
      when(() => remote.setSpaceAlerts(any(), enabled: any(named: 'enabled')))
          .thenAnswer((_) async {});
      await repository.refresh();
      clearInteractions(remote);
    });

    Future<void> change(
      AlertSettings Function(AlertSettings settings) change,
    ) async => expect((await repository.changeSettings(change)).isOk, isTrue);

    test('sends only what differs', () async {
      await change((s) => s.withKind(AlertKind.requests, on: true));
      verify(() => remote.updateSettings('u1', {'change_requests': true}));

      await change((s) => s.withLargeExpense(null).withDiscretion(on: true));
      verify(
        () => remote.updateSettings('u1', {
          'large_expense_cents': null,
          'discreet': true,
        }),
      );

      await change((s) => s.withThreshold(120, on: true));
      verify(() => remote.setThresholds(null, [80, 100, 120]));

      await change((s) => s.withThreshold(90, on: true, budgetId: 'rent'));
      verify(() => remote.setThresholds('rent', [80, 90, 100, 120]));

      await change((s) => s.withUsualThresholds('food'));
      verify(() => remote.resetThresholds('food'));

      await change((s) => s.withBudgetsOf('home', on: true));
      verify(() => remote.setSpaceAlerts('home', enabled: true));

      await change((s) => s.withBudgetsOf('trip', on: false));
      verify(() => remote.setSpaceAlerts('trip', enabled: false));

      // Nothing differs any more.
      await change((s) => s.withDiscretion(on: true));
      verifyNoMoreInteractions(remote);

      final settings = await cached();
      expect(settings.kinds, {...AlertKind.values});
      expect(settings.largeExpense, isNull);
      expect(settings.discreet, isTrue);
      expect(settings.thresholds, [80, 100, 120]);
      expect(settings.ownThresholds, {
        'rent': [80, 90, 100, 120],
      });
      expect(settings.mutedSpaces, {'trip'});
    });

    test('shows at once, and goes back when the server refuses', () async {
      final sent = Completer<void>();
      when(() => remote.updateSettings(any(), any()))
          .thenAnswer((_) => sent.future);
      final result = repository.changeSettings(
        (s) => s.withDiscretion(on: true),
      );
      await pumpEventQueue();
      expect((await cached()).discreet, isTrue);

      sent.completeError(
        const PostgrestException(message: 'no', code: '42501'),
      );
      expect((await result).failureOrNull, isA<UnauthorizedFailure>());
      expect((await cached()).discreet, isFalse);
    });

    test('a change survives another one the server refuses', () async {
      final sent = {'discreet': Completer<void>(), 'budget': Completer<void>()};
      when(() => remote.updateSettings(any(), any())).thenAnswer((call) {
        final columns = call.positionalArguments.last as Map<String, Object?>;
        return sent[columns.containsKey('discreet') ? 'discreet' : 'budget']!
            .future;
      });
      final refused = repository.changeSettings(
        (s) => s.withDiscretion(on: true),
      );
      await pumpEventQueue();
      final kept = repository.changeSettings(
        (s) => s.withKind(AlertKind.budgets, on: false),
      );
      await pumpEventQueue();
      sent['discreet']!.completeError(
        const PostgrestException(message: 'no', code: '42501'),
      );
      expect((await refused).isOk, isFalse);
      sent['budget']!.complete();
      expect((await kept).isOk, isTrue);

      final settings = await cached();
      expect(settings.kinds, isNot(contains(AlertKind.budgets)));
      expect(settings.discreet, isFalse);
    });

    test('the server gets the changes in their order', () async {
      final first = Completer<void>();
      final received = <Object?>[];
      when(() => remote.setThresholds(any(), any())).thenAnswer((call) {
        received.add(call.positionalArguments.last);
        return received.length == 1 ? first.future : Future.value();
      });
      final changes = [
        repository.changeSettings((s) => s.withThreshold(90, on: true)),
        repository.changeSettings((s) => s.withThreshold(80, on: false)),
      ];
      await pumpEventQueue();
      expect((await cached()).thresholds, [90, 100]);
      expect(received, [
        [80, 90, 100],
      ]);

      first.complete();
      await changes.wait;
      expect(received, [
        [80, 90, 100],
        [90, 100],
      ]);
      expect((await cached()).thresholds, [90, 100]);
    });

    test('a sync that started before does not undo a change', () async {
      final old = Completer<NotificationSettingsDto>();
      when(remote.fetchSettings).thenAnswer((_) => old.future);
      final sync = repository.refresh();
      await change((s) => s.withDiscretion(on: true));
      old.complete(settings);

      expect((await sync).isOk, isTrue);
      expect((await cached()).discreet, isTrue);
      // The next one brings what the server has.
      expect((await repository.refresh()).isOk, isTrue);
      expect((await cached()).discreet, isFalse);
    });
  });
}

/// The network is gone.
class ClientExceptionStub implements Exception;
