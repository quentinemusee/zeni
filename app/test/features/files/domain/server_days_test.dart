import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';

import '../../../support/demo_household.dart';
import '../../../support/fake_supabase.dart';

/// The server refuses a whole file for one day it does not take: the reader
/// must leave such a row out, and the fake server must refuse what the real
/// one does (`private.check_import_lines`).
void main() {
  late FakeSupabase server;

  setUp(() async {
    server = FakeSupabase();
    await server.client.auth.setInitialSession(FakeSupabase.session());
  });
  tearDown(() => expect(server.surprises, isEmpty));

  final today = FakeSupabase.defaultToday;
  String written(DateTime day) =>
      '${'${day.day}'.padLeft(2, '0')}/${'${day.month}'.padLeft(2, '0')}/'
      '${'${day.year}'.padLeft(4, '0')}';
  DateTime ahead(int days) =>
      DateTime(today.year, today.month, today.day + days);

  /// What the server answers to [days], each the day of a line.
  Future<Object?> ask(Iterable<DateTime> days) => server.client.rpc<Object?>(
    'preview_import',
    params: {
      'p_account_id': DemoHousehold.checking,
      'p_lines': [
        for (final (index, day) in days.indexed)
          {
            'line': index + 1,
            'booked_at': DemoHousehold.day(day),
            'amount_cents': -999,
            'raw_label': 'ABONNEMENT',
          },
      ],
    },
  );

  Matcher refuses() => throwsA(
    isA<PostgrestException>()
        .having((error) => error.code, 'code', '22023')
        .having((error) => error.message, 'message', 'invalid line'),
  );

  test('the server takes every day that the reader keeps', () async {
    final days = [
      for (var days = 10; days >= -3; days--) ahead(days),
      DateTime(1970),
      DateTime(1969, 12, 31),
      DateTime(9999, 12, 31),
    ];
    final reading =
        ReadStatement(currency: Currency.eur, today: today, accountName: '')(
          utf8.encode(
            [
              'Date;Libellé;Montant',
              for (final day in days) '${written(day)};ABONNEMENT;-9,99',
            ].join('\n'),
          ),
        );
    final statement = (reading as StatementRead).statement;
    final kept = [for (final line in statement.lines) line.bookedAt];
    expect(kept, [
      for (var days = 6; days >= -3; days--) ahead(days),
      DateTime(1970),
    ]);
    expect([
      for (final row in statement.skipped) row.reason,
    ], List.filled(6, SkipReason.farDay));
    await expectLater(ask(kept), completes);
  });

  test('the server refuses a file for one day too far', () async {
    // A week ahead, by its own clock.
    await expectLater(ask([today, ahead(7)]), completes);
    await expectLater(ask([today, ahead(8)]), refuses());
    await expectLater(ask([today, DateTime(9999, 12, 31)]), refuses());
    await expectLater(ask([today, DateTime(1970)]), completes);
    await expectLater(ask([today, DateTime(1969, 12, 31)]), refuses());
  });
}
