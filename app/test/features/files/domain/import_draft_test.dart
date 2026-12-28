import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';

StatementLine line(int number, int day, int cents) => StatementLine(
  number: number,
  bookedAt: DateTime(2026, 12, day),
  amount: Money.eur(cents),
  label: 'LINE $number',
);

ImportDraft draft({StatedBalance? stated, Set<int> known = const {2}}) =>
    ImportDraft(
      statement: Statement(
        table: const StatementTable(rows: [], start: 0, columns: []),
        layout: const StatementLayout(),
        lines: [line(0, 14, -4567), line(1, 10, 185000), line(2, 3, -1250)],
        skipped: const [],
        balance: stated,
      ),
      preview: ImportPreview(
        known: known,
        balance: const Money.eur(50000),
        countedUntil: DateTime(2026, 12, 10),
      ),
    );

void main() {
  List<int> addedBy(ImportDraft draft) => [
    for (final line in draft.added) line.number,
  ];

  test('what is new is added, what is known is not', () {
    final asked = draft();
    expect(addedBy(asked), [0, 1]);
    expect(asked.statement.lines.map(asked.isKnown), [false, false, true]);
    expect(
      asked.statement.lines.map(asked.choiceOf),
      everyElement(LineChoice.addIfNew),
    );
  });

  test('the user decides otherwise, and changes their mind', () {
    final asked = draft();
    final [first, _, last] = asked.statement.lines;
    final changed = asked.toggle(first).toggle(last);
    expect(addedBy(changed), [1, 2]);
    expect(changed.statement.lines.map(changed.choiceOf), [
      LineChoice.leaveOut,
      LineChoice.addIfNew,
      LineChoice.add,
    ]);
    expect(addedBy(changed.toggle(first).toggle(last)), [0, 1]);
  });

  test('the balance moves by what it does not count yet', () {
    final asked = draft();
    expect(asked.balanceSource, BalanceSource.computed);
    // The salary of the 10th is already in it.
    expect(asked.balance, const Money.eur(45433));
    expect(asked.toggle(asked.statement.lines.first).balance.cents, 50000);
  });

  test('the balance of the file wins when it is as recent', () {
    final asked = draft(
      stated: (amount: const Money.eur(234567), date: DateTime(2026, 12, 14)),
    );
    expect(asked.balanceSource, BalanceSource.file);
    expect(asked.balance, const Money.eur(234567));
    expect(asked.toggle(asked.statement.lines.first).balance.cents, 234567);

    final older = draft(
      stated: (amount: const Money.eur(234567), date: DateTime(2026, 12, 9)),
    );
    expect(older.statedBalance, isNull);
    expect(older.balanceSource, BalanceSource.computed);
  });

  test('the user prefers another balance', () {
    final asked = draft(
      stated: (amount: const Money.eur(234567), date: DateTime(2026, 12, 14)),
    );
    expect(
      asked.withBalance(BalanceSource.computed).balance,
      const Money.eur(45433),
    );
    final typed = asked.withBalance(
      BalanceSource.typed,
      typed: const Money.eur(100),
    );
    expect(typed.balance, const Money.eur(100));
    expect(
      typed.toggle(asked.statement.lines.first).balance,
      const Money.eur(100),
    );
  });

  test('an import that was done tells what it did', () {
    final done = AccountImport(
      id: 'import',
      accountId: 'account',
      importedAt: DateTime(2026, 12, 16),
      addedCount: 34,
    );
    expect(
      (done.id, done.accountId, done.importedAt, done.addedCount),
      ('import', 'account', DateTime(2026, 12, 16), 34),
    );
  });
}
