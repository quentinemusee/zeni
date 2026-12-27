import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the texts of each language owe to their readers.
void main() {
  Map<String, String> texts(String language) {
    final file = File('l10n/app_$language.arb').readAsStringSync();
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(file) as Map<String, Object?>).entries)
        if (!key.startsWith('@')) key: '$value',
    };
  }

  test('every text is translated', () {
    expect(texts('fr').keys, unorderedEquals(texts('en').keys));
  });

  test('no French line starts with a punctuation mark', () {
    // Only a non-breaking space keeps it on the line of the word before.
    final alone = RegExp(' [:;?!%»]|« ');
    expect(texts('fr').values.where(alone.hasMatch), isEmpty);
  });
}
