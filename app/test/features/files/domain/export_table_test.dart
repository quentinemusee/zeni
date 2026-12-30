import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/export_table.dart';
import 'package:zeni/features/files/domain/entities/file_text.dart';

void main() {
  final table = ExportTable(
    columns: const ['Date', 'Opération', 'Montant', 'Parts'],
    rows: [
      [DateTime(2026, 2, 3), 'Café; croissant', const Money.eur(-1250), 2],
      [DateTime(2026, 12, 14), '=1+1', const Money.eur(100050), null],
    ],
  );

  test('is a table for the spreadsheets of France', () {
    expect(
      utf8.decode(table.encode(decimalSeparator: ',')),
      'Date;Opération;Montant;Parts\r\n'
      '2026-02-03;"Café; croissant";-12,50;2\r\n'
      "2026-12-14;'=1+1;1000,50;\r\n",
    );
  });

  test('is a table for the spreadsheets of England', () {
    expect(
      utf8.decode(table.encode(decimalSeparator: '.')),
      'Date,Opération,Montant,Parts\r\n'
      // Between quotes: a spreadsheet of France would cut it there.
      '2026-02-03,"Café; croissant",-12.50,2\r\n'
      "2026-12-14,'=1+1,1000.50,\r\n",
    );
  });

  test('starts with the mark that tells Excel its accents', () {
    final bytes = table.encode(decimalSeparator: ',');
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(readCells(decodeText(bytes)!, ';').first.first, 'Date');
  });
}
