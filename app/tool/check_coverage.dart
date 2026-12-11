// Fails when the domain layer is not fully covered by tests.
//
// Usage (after `flutter test --coverage`):
//   dart run tool/check_coverage.dart [coverage/lcov.info]
//
// Gated files: lib/features/*/domain/** and the pure-Dart value types of
// lib/core (money, result). A gated file missing from the report fails too,
// unless it has no executable code (abstract interfaces).
// The tool prints its report on purpose.
// ignore_for_file: avoid_print

import 'dart:io';

final _gated = [
  RegExp(r'^lib/features/[^/]+/domain/.+\.dart$'),
  RegExp(r'^lib/core/(money|result)/.+\.dart$'),
];

final _generated = RegExp(r'\.(g|freezed)\.dart$');

void main(List<String> args) {
  final report = File(args.isEmpty ? 'coverage/lcov.info' : args.first);
  if (!report.existsSync()) {
    stderr.writeln('${report.path} not found: run flutter test --coverage');
    exit(2);
  }

  final covered = _parseLcov(report.readAsLinesSync());
  final gatedFiles =
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .map((file) => file.path.replaceAll(r'\', '/'))
          .where(_isGated)
          .toList()
        ..sort();

  final problems = <String>[];
  for (final path in gatedFiles) {
    final lines = covered[path];
    if (lines == null) {
      if (_hasExecutableCode(File(path).readAsStringSync())) {
        problems.add('$path: never loaded by any test');
      }
      continue;
    }
    final missed = [
      for (final MapEntry(:key, :value) in lines.entries)
        if (value == 0) key,
    ]..sort();
    if (missed.isNotEmpty) {
      problems.add('$path: lines ${missed.join(', ')} not covered');
    }
  }

  if (problems.isEmpty) {
    print('Domain coverage: 100 % (${gatedFiles.length} files).');
    return;
  }
  stderr
    ..writeln('Domain coverage below 100 %:')
    ..writeAll(problems.map((p) => '  $p\n'));
  exit(1);
}

bool _isGated(String path) =>
    !_generated.hasMatch(path) && _gated.any((p) => p.hasMatch(path));

/// File path -> (line -> hit count).
Map<String, Map<int, int>> _parseLcov(List<String> lines) {
  final result = <String, Map<int, int>>{};
  Map<int, int>? current;
  for (final line in lines) {
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll(r'\', '/');
      final index = path.indexOf('lib/');
      current = result[path.substring(index < 0 ? 0 : index)] = {};
    } else if (line.startsWith('DA:') && current != null) {
      final [lineNumber, hits, ...] = line.substring(3).split(',');
      current.update(
        int.parse(lineNumber),
        (previous) => previous + int.parse(hits),
        ifAbsent: () => int.parse(hits),
      );
    }
  }
  return result;
}

bool _hasExecutableCode(String source) {
  final withoutComments = source.replaceAll(RegExp('//.*'), '');
  return RegExp(r'\)\s*(async\s*\*?\s*)?(\{|=>)').hasMatch(withoutComments);
}
