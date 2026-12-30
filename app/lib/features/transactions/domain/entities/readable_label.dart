import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// A name people recognize, from the label a bank gives.
///
/// `CB LIDL 1204 VILLEURBANNE 12/11` becomes `Lidl Villeurbanne`, and the
/// [counterparty] wins when the bank names it. For display only: the rules
/// and the server work on the normalized label.
String readableLabel(String rawLabel, {String? counterparty}) {
  final source = (counterparty ?? '').trim().isEmpty
      ? _shopAndTown(rawLabel)
      : counterparty!;
  final words = source.split(_spaces).where((word) => word.isNotEmpty).toList();
  final kept = _withoutNoise(words);
  return _capitalized(kept.isEmpty ? words : kept);
}

/// The [label] of a bank without the backslashes some put between its parts.
String withoutSeparators(String label) =>
    label.contains(r'\') ? label.replaceAll(_separators, ' ').trim() : label;

/// The shop and its town when [label] is that of a card payment not booked
/// yet, `ESCOTA\MANDELIEU LA\ FR`: the country goes, a website too, and so
/// does the small word that a town cut at 13 characters may end with.
String _shopAndTown(String label) {
  final match = _shop.firstMatch(label);
  if (match == null) return withoutSeparators(label);
  final town = match.group(2)!.trim().split(_spaces);
  while (town.isNotEmpty &&
      (_small.contains(_fold(town.last)) ||
          _website.hasMatch(_fold(town.last)))) {
    town.removeLast();
  }
  return [match.group(1)!.trim(), ...town].join(' ');
}

final _separators = RegExp(r'[\\\s]+');
final _shop = RegExp(r'^([^\\]+)\\([^\\]*)\\\s*[A-Za-z]{2,3}$');
final _spaces = RegExp(r'[\s_]+');
final _date = RegExp(r'^\d{1,2}[/.\-]\d{1,2}([/.\-]\d{2,4})?$');
final _number = RegExp(r'^\d{3,}$');
final _cardNumber = RegExp(r'^(cb|carte|x+|\*+)[*x]*\d{2,}$');
final _digit = RegExp(r'\d');
final _www = RegExp(r'^www\.', caseSensitive: false);
final _website = RegExp(r'^(www\.)?[\w-]+\.(com|fr|net|org|eu|io|co)$');
final _lowerCase = RegExp('[a-zà-ÿ]');
final _vowel = RegExp('[aeiouyàâäéèêëîïôöùûü]', caseSensitive: false);

/// Words telling how the money moved, at the start of a label.
const _means = {
  'cb', 'carte', 'card', 'paiement', 'payment', 'achat', 'facture', //
  'prlv', 'prelevement', 'prelevt', 'prlvt', 'sepa', 'sdd', 'sct',
  'vir', 'virement', 'vrt', 'inst', 'instantane', 'recu', 'emis',
  'europeen', 'web', 'permanent', 'perm', 'par', 'bancaire', 'du',
};

/// Words linking the means to the name: `VIR SEPA RECU DE …`.
const _links = {'de', 'vers', 'pour', 'from', 'to'};

/// Payment services standing before the shop's name.
const _services = {'sumup', 'sq', 'zettle', 'izettle', 'spc', 'lyf'};

/// Words after which a bank only writes references.
const _references = {
  'ref', 'reference', 'mandat', 'ics', 'rum', 'rcur', 'mref', 'ref:', //
};

/// Words that say nothing at the end of a label.
const _endings = {
  'cb', 'carte', 'fr', 'fra', 'gb', 'lu', 'ie', 'nl', 'es', 'it', 'be', //
  'sa', 'sas', 'sasu', 'sarl', 'eurl', 'snc', 'ltd', 'gmbh', 'inc', 'llc',
  'com',
};

/// Small words written in lower case inside a name.
const _small = {
  'de', 'du', 'des', 'la', 'le', 'les', 'et', 'au', 'aux', 'en', 'sur', //
  'chez', 'of', 'the', 'and', 'pour',
};

/// Names with a spelling of their own.
const _spellings = {
  'amzn': 'Amazon',
  'bnp': 'BNP',
  'c&a': 'C&A',
  'caf': 'CAF',
  'cic': 'CIC',
  'cpam': 'CPAM',
  'dab': 'DAB',
  'dgfip': 'DGFiP',
  'edf': 'EDF',
  'engie': 'Engie',
  'gmf': 'GMF',
  'h&m': 'H&M',
  'ikea': 'IKEA',
  'kfc': 'KFC',
  'lcl': 'LCL',
  'ldds': 'LDDS',
  'maaf': 'MAAF',
  'macif': 'Macif',
  'maif': 'MAIF',
  'mcdonalds': "McDonald's",
  "mcdonald's": "McDonald's",
  'mma': 'MMA',
  'mktp': 'Marketplace',
  'paypal': 'PayPal',
  'pea': 'PEA',
  'playstation': 'PlayStation',
  'ratp': 'RATP',
  'sepa': 'SEPA',
  'sncf': 'SNCF',
  'tcl': 'TCL',
  'totalenergies': 'TotalEnergies',
  'urssaf': 'Urssaf',
  'youtube': 'YouTube',
};

String _fold(String word) => foldText(word);

List<String> _withoutNoise(List<String> words) {
  var start = 0;
  while (start < words.length && _isMeans(words[start])) {
    start++;
  }
  if (start > 0 &&
      start < words.length &&
      _links.contains(_fold(words[start]))) {
    start++;
  }
  final kept = <String>[];
  for (final word in words.skip(start)) {
    final folded = _fold(word);
    if (kept.isNotEmpty && _references.contains(folded)) break;
    // `NETFLIX.COM`: the name of the shop is the one of its website.
    final site = _website.hasMatch(folded)
        ? word.replaceFirst(_www, '').split('.').first
        : word;
    final name = site.replaceAll('*', ' ').trim();
    if (_isNumbering(folded) || name.isEmpty) continue;
    kept.addAll(name.split(' '));
  }
  if (kept.length > 1 && _services.contains(_fold(kept.first))) {
    kept.removeAt(0);
  }
  while (kept.length > 1 && _endings.contains(_fold(kept.last))) {
    kept.removeLast();
  }
  return kept;
}

bool _isMeans(String word) {
  final folded = _fold(word);
  return _means.contains(folded) || _isNumbering(folded);
}

/// Whether [folded] is a date, a card number or a reference.
bool _isNumbering(String folded) =>
    _date.hasMatch(folded) ||
    _number.hasMatch(folded) ||
    _cardNumber.hasMatch(folded) ||
    _digit.allMatches(folded).length >= 4;

String _capitalized(List<String> words) => [
  for (final (index, word) in words.indexed)
    _capitalizedWord(word, first: index == 0),
].join(' ');

String _capitalizedWord(String word, {required bool first}) {
  final folded = _fold(word);
  if (_spellings[folded] case final spelling?) return spelling;
  if (_lowerCase.hasMatch(word)) {
    return first ? _withCapital(word) : word;
  }
  if (!first && _small.contains(folded)) return word.toLowerCase();
  // Initials: SFR, TCL.
  if (word.length <= 4 && !_vowel.hasMatch(word)) return word;
  return word
      .split('-')
      .map(
        (part) => part
            .split("'")
            .indexed
            .map(
              (piece) => piece.$1 > 0 && piece.$2.length == 1
                  ? piece.$2.toLowerCase()
                  : _withCapital(piece.$2.toLowerCase()),
            )
            .join("'"),
      )
      .join('-');
}

String _withCapital(String word) =>
    word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);
