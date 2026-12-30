/// The labels among [labels] where the bank cut a name short, by label, with
/// that name whole.
///
/// Some banks keep 24 characters of the name on their transfers:
/// `VIR INST MONSIEUR MARTIN ALEXAND`. The end of its last word comes from
/// the other labels that hold the same name, and only when they all agree:
/// nothing is guessed.
Map<String, String> wholeLabels(Iterable<String> labels) {
  final all = labels.toSet();
  // The labels to complete, by the name they cut.
  final cut = <String, List<RegExpMatch>>{};
  for (final label in all) {
    if (_cut.firstMatch(label) case final match?) {
      (cut[match.group(2)!.toUpperCase()] ??= []).add(match);
    }
  }
  final whole = <String, String>{};
  for (final MapEntry(key: name, value: matches) in cut.entries) {
    final same = RegExp(
      '(?<!$_letter)${RegExp.escape(name)}($_letter*)',
      caseSensitive: false,
      unicode: true,
    );
    final cutToo = {for (final match in matches) match.input};
    final ends = {
      for (final label in all)
        if (!cutToo.contains(label))
          for (final match in same.allMatches(label))
            match.group(1)!.toUpperCase(),
    };
    // Written elsewhere without anything more, the name was whole.
    if (ends.length != 1 || ends.single.isEmpty) continue;
    for (final match in matches) {
      whole[match.input] =
          '${match.group(1)}${match.group(2)}${ends.single}'
          '${match.input.substring(match.end)}';
    }
  }
  return whole;
}

const _letter = r'\p{L}';

/// A name as long as the bank allows, that ends with a letter.
final _cut = RegExp(
  r'^(VIR INST |VIREMENT EMIS WEB )(\S.{22}\p{L})(?= |$)',
  unicode: true,
);
