// Reflective tests are discovered by name, as the analyzer team does.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';
import 'package:zeni_lints/main.dart';
import 'package:zeni_lints/src/avoid_hardcoded_ui_strings.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidHardcodedUiStringsTest);
  });
}

@reflectiveTest
class AvoidHardcodedUiStringsTest extends AnalysisRuleTest {
  @override
  bool get addFlutterPackageDep => true;

  @override
  void setUp() {
    rule = AvoidHardcodedUiStrings();
    super.setUp();
  }

  Future<void> _expectLints(String code, List<String> literals) =>
      assertDiagnostics(code, [
        for (final literal in literals)
          lint(code.indexOf(literal), literal.length),
      ]);

  Future<void> test_textLiteral() async {
    const code = '''
import 'package:flutter/widgets.dart';
Widget f() => const Text('Hello');
''';
    await _expectLints(code, ["'Hello'"]);
  }

  Future<void> test_interpolationWithLetters() async {
    const code = r'''
import 'package:flutter/widgets.dart';
Widget f(int n) => Text('$n items');
''';
    await _expectLints(code, [r"'$n items'"]);
  }

  Future<void> test_adjacentStrings() async {
    const code = '''
import 'package:flutter/widgets.dart';
Widget f() => const Text('Hello ' 'world');
''';
    await _expectLints(code, ["'Hello ' 'world'"]);
  }

  Future<void> test_textSpan() async {
    const code = '''
import 'package:flutter/painting.dart';
TextSpan f() => const TextSpan(text: 'Hello');
''';
    await _expectLints(code, ["'Hello'"]);
  }

  Future<void> test_noLetters() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
Widget f(int n) => Text('$n · 42 %');
''');
  }

  Future<void> test_variable() async {
    await assertNoDiagnostics('''
import 'package:flutter/widgets.dart';
Widget f(String label) => Text(label);
''');
  }

  Future<void> test_allowedParameter() async {
    await assertNoDiagnostics('''
import 'package:flutter/widgets.dart';
class Field extends StatelessWidget {
  const Field({required this.restorationId});
  final String restorationId;
  @override
  Widget build(BuildContext context) => this;
}
Widget f() => const Field(restorationId: 'title');
''');
  }

  Future<void> test_assetConstructor() async {
    await assertNoDiagnostics('''
class Widget {}
class Picture extends Widget {
  Picture.asset(String name);
}
Widget f() => Picture.asset('logo');
''');
  }

  Future<void> test_nonWidget() async {
    await assertNoDiagnostics('''
class Key {
  const Key(String value);
}
Key f() => const Key('home');
''');
  }

  Future<void> test_pluginRegistersTheRule() async {
    expect(ZeniLintsPlugin().name, 'zeni_lints');
  }
}
