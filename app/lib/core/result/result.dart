import 'package:meta/meta.dart';
import 'package:zeni/core/result/failure.dart';

/// The outcome of an operation that can fail: either [Ok] or [Err].
///
/// Use pattern matching to consume it:
///
/// ```dart
/// switch (await repository.signIn()) {
///   case Ok(:final value): ...
///   case Err(:final failure): ...
/// }
/// ```
@immutable
sealed class Result<T, F extends Failure> {
  const new();

  /// Whether this is an [Ok].
  bool get isOk => this is Ok<T, F>;

  /// The value if this is an [Ok], otherwise `null`.
  T? get valueOrNull => switch (this) {
    Ok(:final value) => value,
    Err() => null,
  };

  /// The failure if this is an [Err], otherwise `null`.
  F? get failureOrNull => switch (this) {
    Ok() => null,
    Err(:final failure) => failure,
  };

  /// Transforms the value of an [Ok], keeping an [Err] unchanged.
  Result<R, F> map<R>(R Function(T value) transform) => switch (this) {
    Ok(:final value) => Ok(transform(value)),
    Err(:final failure) => Err(failure),
  };
}

/// A successful [Result].
final class Ok<T, F extends Failure> extends Result<T, F> {
  /// Creates a successful result holding [value].
  const new(this.value);

  /// The produced value.
  final T value;

  @override
  bool operator ==(Object other) => other is Ok<T, F> && other.value == value;

  @override
  int get hashCode => Object.hash(Ok, value);

  @override
  String toString() => 'Ok($value)';
}

/// A failed [Result].
final class Err<T, F extends Failure> extends Result<T, F> {
  /// Creates a failed result holding [failure].
  const new(this.failure);

  /// The reason of the failure.
  final F failure;

  @override
  bool operator ==(Object other) =>
      other is Err<T, F> && other.failure == failure;

  @override
  int get hashCode => Object.hash(Err, failure);

  @override
  String toString() => 'Err($failure)';
}
