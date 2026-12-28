import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/files/data/drift_imports_repository.dart';
import 'package:zeni/features/files/data/imports_remote_data_source.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';

import '../../support/demo_household.dart';
import '../../support/fake_postgrest.dart';
import '../../support/fake_supabase.dart';

StatementLine line(
  int number,
  int day,
  String label,
  int cents, {
  String? counterparty,
}) => StatementLine(
  number: number,
  bookedAt: DateTime(2026, 12, day),
  amount: Money.eur(cents),
  label: label,
  counterparty: counterparty,
);

void main() {
  late AppDatabase database;
  late FakeSupabase server;
  late DriftImportsRepository repository;

  setUp(() async {
    server = FakeSupabase();
    await server.client.auth.setInitialSession(FakeSupabase.session());
    database = AppDatabase(NativeDatabase.memory());
    repository = DriftImportsRepository(
      database,
      ImportsRemoteDataSource(server.client),
    );
  });
  tearDown(() async {
    await database.close();
    expect(server.surprises, isEmpty);
  });

  // The rent of the 5th and the phone of the 12th are in the demo.
  final lines = [
    line(4, 14, 'CB LIBRAIRIE DES HALLES', -2350, counterparty: 'Librairie'),
    line(3, 13, 'VIR FREE MOBILE', -1999),
    line(2, 5, 'PRLV SEPA REGIE DU RHONE LOYER', -78000),
  ];

  Future<ImportDraft> draft({StatedBalance? stated}) async {
    final preview = await repository.preview(DemoHousehold.checking, lines);
    return ImportDraft(
      statement: Statement(
        table: const StatementTable(rows: [], start: 0, columns: []),
        layout: const StatementLayout(),
        lines: lines,
        skipped: const [],
        balance: stated,
      ),
      preview: (preview as Ok<ImportPreview, Failure>).value,
    );
  }

  Future<int> importNow(String id, ImportDraft draft) async {
    final result = await repository.importLines(
      id,
      DemoHousehold.checking,
      draft,
    );
    return (result as Ok<int, Failure>).value;
  }

  Object? balance() => server.data.accounts.firstWhere(
    (row) => row['id'] == DemoHousehold.checking,
  )['balance_cents'];

  test('asks what is known, imports the rest, and undoes it', () async {
    final asked = await draft();
    expect(asked.preview.known, {2, 3});
    expect(asked.preview.balance, const Money.eur(184632));
    expect(asked.preview.countedUntil, DateTime(2026, 12, 16));

    expect(await importNow('first', asked), 1);
    // The answer got lost: asking again changes nothing.
    expect(await importNow('first', asked), 1);
    expect(balance(), 184632);

    expect(await repository.watchLastImports().first, isNull);
    expect((await repository.refresh()).isOk, isTrue);
    final done = (await repository.watchLastImports().first)!;
    expect(done.keys, [DemoHousehold.checking]);
    expect(done.values.single.id, 'first');
    expect(done.values.single.addedCount, 1);
    expect(done.values.single.importedAt.isUtc, isFalse);

    expect((await repository.undo('first')).isOk, isTrue);
    await repository.refresh();
    expect(await repository.watchLastImports().first, isEmpty);
    expect(await importNow('second', await draft()), 1);
  });

  test('sends what the user decided, and the balance of the file', () async {
    final asked = await draft(
      stated: (amount: const Money.eur(99000), date: DateTime(2026, 12, 16)),
    );
    final [book, _, rent] = lines;
    expect(await importNow('id', asked.toggle(book).toggle(rent)), 1);
    expect(balance(), 99000);
    expect(server.data.transactions.last['raw_label'], rent.label);

    // Only the last import of the account can be undone.
    expect(await importNow('other', await draft()), 1);
    final refused = await repository.undo('id');
    expect(refused.failureOrNull, isA<InvalidInputFailure>());
    await repository.refresh();
    final last = (await repository.watchLastImports().first)!;
    expect(last.values.single.id, 'other');
  });

  test('knows nothing as long as the server does not', () async {
    server.missing.add('account_imports');
    expect((await repository.refresh()).isOk, isTrue);
    expect(await repository.watchLastImports().first, isNull);
  });

  test('says when the server refuses', () async {
    final card = await repository.preview(DemoHousehold.card, lines);
    expect(card.failureOrNull, isA<InvalidInputFailure>());
    server.failures['account_imports'] = const FakePostgrestError(
      'XX000',
      'broken',
    );
    expect((await repository.refresh()).failureOrNull, isNotNull);
  });
}
