/// The language chosen by the user for the interface.
enum AppLanguage {
  /// Follow the device language (stored as `null`).
  system(null),

  /// French.
  french('fr'),

  /// English.
  english('en');

  new(this.code);

  /// The language code stored in the profile, `null` for [system].
  final String? code;

  /// The language stored as [code]; unknown codes fall back to [system].
  static AppLanguage fromCode(String? code) => values.firstWhere(
    (language) => language.code == code,
    orElse: () => system,
  );
}
