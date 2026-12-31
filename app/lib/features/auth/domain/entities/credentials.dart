import 'dart:convert';

/// What a password must be to open an account.
abstract final class PasswordRule {
  /// The shortest password accepted; the server checks the same length.
  static const minLength = 10;

  /// The most bytes of a password: the server refuses more, and an accent
  /// takes two.
  static const maxBytes = 72;

  /// Whether [password] can be chosen.
  static bool accepts(String password) =>
      password.length >= minLength && !isTooLong(password);

  /// Whether [password] has more than the server can check.
  static bool isTooLong(String password) =>
      utf8.encode(password).length > maxBytes;
}

/// The code of a mail, typed where the mail cannot be opened: on the phone,
/// while the mail is read elsewhere.
abstract final class MailCode {
  static final _digits = RegExp(r'^\d{6,10}$');

  /// What was [typed], without the spaces that a reader adds.
  static String clean(String typed) => typed.replaceAll(RegExp(r'\s'), '');

  /// Whether [typed] may be a code: only the server knows how many digits it
  /// gives.
  static bool accepts(String typed) => _digits.hasMatch(clean(typed));
}

final _address = RegExp(r'^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$');

/// Whether [text] looks like an email address. Only the server knows whether
/// mails reach it.
bool isEmailAddress(String text) =>
    text.length <= 254 && _address.hasMatch(text);
