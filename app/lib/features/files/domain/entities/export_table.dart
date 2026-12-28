import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/file_text.dart';

/// A table for the spreadsheets.
@immutable
final class ExportTable {
  /// Creates a table.
  const new({required this.columns, required this.rows});

  /// The names of its columns.
  final List<String> columns;

  /// The cells of each row, in the order of [columns]: a text, an amount, a
  /// day, a number, or `null` for an empty cell.
  final List<List<Object?>> rows;

  /// Its file, written so that spreadsheets open it as a table: where numbers
  /// have a comma as their [decimalSeparator], a semicolon stands between the
  /// cells.
  Uint8List encode({required String decimalSeparator}) {
    String written(Object? cell) => switch (cell) {
      null => '',
      Money() => cell.toInputString(decimalSeparator: decimalSeparator),
      DateTime(:final year, :final month, :final day) =>
        '${_padded(year, 4)}-${_padded(month, 2)}-${_padded(day, 2)}',
      int() => '$cell',
      _ => asTextCell('$cell'),
    };
    final text = writeCells([
      columns,
      for (final row in rows) [for (final cell in row) written(cell)],
    ], decimalSeparator == ',' ? ';' : ',');
    // Without this mark, Excel takes the accents for something else.
    return utf8.encode('\uFEFF$text');
  }

  static String _padded(int number, int width) => '$number'.padLeft(width, '0');
}
