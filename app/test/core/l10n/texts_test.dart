import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the texts of each language owe to their readers.
void main() {
  Map<String, Object?> file(String language) {
    final text = File('l10n/app_$language.arb').readAsStringSync();
    return jsonDecode(text) as Map<String, Object?>;
  }

  Map<String, String> texts(String language) => {
    for (final MapEntry(:key, :value) in file(language).entries)
      if (!key.startsWith('@')) key: '$value',
  };

  test('every text is translated', () {
    expect(texts('fr').keys, unorderedEquals(texts('en').keys));
  });

  test('no French line starts with a punctuation mark', () {
    // Only a non-breaking space keeps it on the line of the word before.
    final alone = RegExp(' [:;?!%»]|« ');
    expect(texts('fr').values.where(alone.hasMatch), isEmpty);
  });

  test('every number keeps its thousands apart', () {
    final bare = [
      for (final MapEntry(:key, :value) in file('en').entries)
        if (value case {'placeholders': final Map<String, Object?> parts})
          for (final part in parts.values)
            if (part case {'type': 'int'} when !part.containsKey('format')) key,
    ];
    expect(bare, isEmpty);
  });
}
