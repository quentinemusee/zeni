import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';

import '../../../support/bank_files.dart';

Statement read(Uint8List bytes) {
  final reading = ReadStatement(
    currency: Currency.eur,
    today: DateTime(2026, 12, 16),
    accountName: 'Compte courant',
  )(bytes);
  return (reading as StatementRead).statement;
}

/// The file in the letters of Windows, as most French banks still write it.
Uint8List windows(String text) => latin1.encode(text.replaceAll('€', '\u0080'));

void main() {
  const amounts = {
    'carrefour': (14, -4567),
    'nova conseil': (10, 185000),
    'regie du rhone': (5, -123456),
    'boulangerie': (3, -1250),
  };

  for (final MapEntry(key: bank, value: text) in bankFiles.entries) {
    group('the file of $bank', () {
      late Statement statement;

      setUp(() => statement = read(utf8.encode(text)));

      test('gives its four operations', () {
        expect(statement.lines, hasLength(4));
        for (final MapEntry(key: name, value: (day, cents))
            in amounts.entries) {
          final line = statement.lines.singleWhere(
            (line) => '${line.label} ${line.counterparty}'
                .toLowerCase()
                .replaceAll('é', 'e')
                .replaceAll('ô', 'o')
                .contains(name),
            orElse: () => fail('no $name in $bank'),
          );
          expect(
            (line.bookedAt, line.amount),
            (DateTime(2026, 12, day), Money.eur(cents)),
            reason: name,
          );
        }
        expect(statement.firstDay, DateTime(2026, 12, 3));
        expect(statement.lastDay, DateTime(2026, 12, 14));
        expect(statement.mostlyBringsMoney, isFalse);
      });

      test('gives the balance it tells', () {
        expect(
          statement.balance?.amount,
          bankFilesWithoutBalance.contains(bank)
              ? null
              : const Money.eur(234567),
        );
      });

      test('reads the same in the letters of Windows', () {
        final windowsStatement = read(windows(text));
        expect(
          [for (final line in windowsStatement.lines) line.label],
          [for (final line in statement.lines) line.label],
        );
        expect(windowsStatement.balance, statement.balance);
      });
    });
  }
}
