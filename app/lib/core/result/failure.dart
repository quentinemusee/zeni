/// A typed error crossing layer boundaries.
///
/// Repositories never let exceptions escape: they return a `Result` holding
/// one of these. The presentation layer maps each case to a translated
/// message, so adding a case is a compile-time checked change.
sealed class Failure {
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
