import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// The text of a file, whatever the program that wrote it: UTF-8, UTF-16 or
/// the letters of Windows. `null` when [bytes] are not a text.
String? decodeText(Uint8List bytes) {
  if (bytes.length > 1) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _utf16(bytes, Endian.little);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) return _utf16(bytes, Endian.big);
  }
  if (bytes.contains(0)) return null;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final byte in bytes)
        if (byte < 0x80 || byte > 0x9F)
          byte
        else
          _windows.codeUnitAt(byte - 0x80),
    ]);
  }
}

/// What Windows writes from 0x80 to 0x9F; elsewhere, its letters are those of
/// Unicode.
const _windows = '€\uFFFD‚ƒ„…†‡ˆ‰Š‹Œ\uFFFDŽ\uFFFD\uFFFD‘’“”•–—˜™š›œ\uFFFDžŸ';

String _utf16(Uint8List bytes, Endian endian) {
  final data = ByteData.sublistView(bytes);
  return String.fromCharCodes([
    for (var at = 2; at + 1 < bytes.length; at += 2) data.getUint16(at, endian),
  ]);
}

/// Far more than what a bank writes in a row, and in a cell. A damaged file may
/// have millions of them, that would keep the phone busy for minutes: what is
/// beyond is left out.
const _mostCells = 100;
const _longestCell = 1000;

/// The cells of a [text] whose cells stand between [separator]s, row by row,
/// up to [mostRows]. The empty rows are left out.
///
/// A cell between quotes may hold separators and line breaks. A quote that
/// closes nowhere is a character like another: the rows below it stay rows.
List<List<String>> readCells(String text, String separator, {int? mostRows}) {
  final rows = <List<String>>[];
  final split = separator.codeUnitAt(0);
  var row = <String>[];
  var at = 0;
  while (at <= text.length && rows.length != mostRows) {
    final (:cell, :end) = _cellAt(text, at, split);
    if (row.length < _mostCells) row.add(cell);
    at = end + 1;
    if (end < text.length && text.codeUnitAt(end) == split) continue;
    if (row.any((cell) => cell.isNotEmpty)) rows.add(row);
    row = [];
  }
  return rows;
}

const _quote = 0x22;
const _lineFeed = 0x0A;
const _carriageReturn = 0x0D;

/// The cell that starts at [start], and where it ends: its separator, the end
/// of its line or the end of the text.
({String cell, int end}) _cellAt(String text, int start, int separator) {
  var open = start;
  while (open < text.length && text[open] == ' ') {
    open++;
  }
  if (open < text.length && text.codeUnitAt(open) == _quote) {
    final close = _closingQuote(text, open);
    if (close != null) {
      final end = _endOfCell(text, close + 1, separator);
      if (text.substring(close + 1, end).trim().isEmpty) {
        final cell = _cut(text, open + 1, close).replaceAll('""', '"');
        return (cell: _clean(cell), end: end);
      }
    }
  }
  final end = _endOfCell(text, start, separator);
  return (cell: _clean(_cut(text, start, end)), end: end);
}

String _cut(String text, int start, int end) =>
    text.substring(start, min(end, start + _longestCell));

int? _closingQuote(String text, int open) {
  var at = text.indexOf('"', open + 1);
  while (at != -1 &&
      at + 1 < text.length &&
      text.codeUnitAt(at + 1) == _quote) {
    at = text.indexOf('"', at + 2);
  }
  return at == -1 ? null : at;
}

int _endOfCell(String text, int start, int separator) {
  var end = start;
  while (end < text.length) {
    final unit = text.codeUnitAt(end);
    if (unit == separator || unit == _lineFeed || unit == _carriageReturn) {
      break;
    }
    end++;
  }
  return end;
}

final _spaces = RegExp(r'\s+');
final _formula = RegExp(r'^="(.*)"$');

/// [cell] on one line, without what spreadsheets write to keep it a text.
String _clean(String cell) {
  final text = cell.replaceAll(_spaces, ' ').trim();
  return _formula.firstMatch(text)?[1]!.trim() ?? text;
}

/// Writes [rows] as a table that spreadsheets open as it is: their cells
/// between [separator]s, each row on its line.
String writeCells(Iterable<List<String>> rows, String separator) => [
  for (final row in rows)
    row.map((cell) => _written(cell, separator)).join(separator),
  '',
].join('\r\n');

final _special = RegExp('["\r\n]');

/// What separates the cells for one spreadsheet or another, whatever
/// separates them in the file: the one that opens it follows the language of
/// its computer, not the one of the phone.
final _anySeparator = RegExp('[,;\t]');
final _number = RegExp(r'^-?\d+([.,]\d+)?$');

/// A text that holds any separator goes between quotes: read with another one
/// than [separator], it would be cut there, and what follows could start a
/// formula. A number stays bare, that is how spreadsheets know it.
String _written(String cell, String separator) =>
    cell.contains(separator) ||
        cell.contains(_special) ||
        (cell.contains(_anySeparator) && !_number.hasMatch(cell))
    ? '"${cell.replaceAll('"', '""')}"'
    : cell;

final _formulaStart = RegExp(r'^[=+\-@\t\r]');

/// [text] as a cell that no spreadsheet takes for a formula.
String asTextCell(String text) =>
    _formulaStart.hasMatch(text) ? "'$text" : text;

final _protected = RegExp(r"^'(?=[=+\-@])");

/// The text that [asTextCell] made safe.
String fromTextCell(String cell) => cell.replaceFirst(_protected, '');
