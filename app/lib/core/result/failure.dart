/// A typed error crossing layer boundaries.
///
/// Repositories never let exceptions escape: they return a `Result` holding
/// one of these. The presentation layer maps each case to a translated
/// message, so adding a case is a compile-time checked change.
sealed class Failure implements Exception {
  const new();
}

/// The server could not be reached.
final class NetworkFailure extends Failure {
  /// Creates a [NetworkFailure].
  const new();
}

/// The user dismissed an interactive flow (for example the account picker).
final class CancelledFailure extends Failure {
  /// Creates a [CancelledFailure].
  const new();
}

/// The request was rejected because the user is not signed in or not allowed.
final class UnauthorizedFailure extends Failure {
  /// Creates an [UnauthorizedFailure].
  const new();
}

/// The requested data does not exist (or is not visible to the user).
final class NotFoundFailure extends Failure {
  /// Creates a [NotFoundFailure].
  const new();
}

/// Anything else. [error] is kept for logging only, never shown to the user.
final class UnexpectedFailure extends Failure {
  /// Creates an [UnexpectedFailure] wrapping [error].
  const new(this.error);

  /// The underlying error.
  final Object error;

  @override
  String toString() => 'UnexpectedFailure($error)';
}

/// The bank or its access provider allows no more syncs today (PSD2 limits
/// unattended access to four a day per account).
final class BankRateLimitedFailure extends Failure {
  /// Creates a [BankRateLimitedFailure].
  const new();
}

/// The bank or the access provider is not responding.
final class BankUnavailableFailure extends Failure {
  /// Creates a [BankUnavailableFailure].
  const new();
}

/// The consent flow did not complete: refused at the bank, expired or
/// replayed.
final class BankConsentFailure extends Failure {
  /// Creates a [BankConsentFailure].
  const new();
}

/// The server has no bank access provider configured yet.
final class BankNotConfiguredFailure extends Failure {
  /// Creates a [BankNotConfiguredFailure].
  const new();
}

/// The parts of a split transaction do not add up to its amount, or one has
/// no category or the wrong sign.
final class InvalidSplitFailure extends Failure {
  /// Creates an [InvalidSplitFailure].
  const new();
}

/// A value entered by the user is out of range (for example an amount that
/// must be positive).
final class InvalidInputFailure extends Failure {
  /// Creates an [InvalidInputFailure].
  const new();
}

/// The address and the password do not go together: no account has that
/// address, or its password is another one. The server does not tell which.
final class WrongCredentialsFailure extends Failure {
  /// Creates a [WrongCredentialsFailure].
  const new();
}

/// An account already signs in with that address.
final class EmailTakenFailure extends Failure {
  /// Creates an [EmailTakenFailure].
  const new();
}

/// The password is too short, too common, or the one it should replace.
final class WeakPasswordFailure extends Failure {
  /// Creates a [WeakPasswordFailure].
  const new();
}

/// The address of the account was never confirmed with the link sent to it.
final class EmailNotConfirmedFailure extends Failure {
  /// Creates an [EmailNotConfirmedFailure].
  const new();
}

/// The server refuses more tries, or more mails, for now.
final class TooManyAttemptsFailure extends Failure {
  /// Creates a [TooManyAttemptsFailure].
  const new();
}

/// The server could not send the mail: its sender refuses the address, has
/// sent too many, or does not answer.
final class MailNotSentFailure extends Failure {
  /// Creates a [MailNotSentFailure].
  const new();
}

/// The code of a mail is not the last one sent to that address, is too old,
/// or was already used. The server does not tell which.
final class WrongCodeFailure extends Failure {
  /// Creates a [WrongCodeFailure].
  const new();
}

/// Someone is signed in: a link of a mail does not take their place.
final class AlreadySignedInFailure extends Failure {
  /// Creates an [AlreadySignedInFailure].
  const new();
}

/// The link of a mail is too old, was already used, or was not asked for
/// from this phone.
final class LinkExpiredFailure extends Failure {
  /// Creates a [LinkExpiredFailure].
  const new();
}
