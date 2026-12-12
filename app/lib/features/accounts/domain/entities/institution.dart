import 'package:meta/meta.dart';

/// A bank that can be linked.
@immutable
final class Institution {
  /// Creates an institution.
  const new({required this.name, required this.country, this.logoUrl});

  /// The bank name, as listed by the provider.
  final String name;

  /// The country (ISO 3166 alpha-2).
  final String country;

  /// The bank logo, when the provider gives one.
  final String? logoUrl;

  /// Whether [query] matches the name, ignoring case and accents.
  bool matches(String query) => _fold(name).contains(_fold(query.trim()));

  static String _fold(String text) {
    const from = 'àâäáãçéèêëíìîïñóòôöõúùûüýÿœ';
    const to = 'aaaaaceeeeiiiinooooouuuuyyœ';
    final lower = text.toLowerCase();
    final buffer = StringBuffer();
    for (final char in lower.split('')) {
      final index = from.indexOf(char);
      buffer.write(index == -1 ? char : to[index]);
    }
    return buffer.toString();
  }

  @override
  bool operator ==(Object other) =>
      other is Institution &&
      other.name == name &&
      other.country == country &&
      other.logoUrl == logoUrl;

  @override
  int get hashCode => Object.hash(name, country, logoUrl);

  @override
  String toString() => 'Institution($name, $country)';
}
