import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';

void main() {
  const ok = Ok<int, Failure>(2);
  const err = Err<int, Failure>(NetworkFailure());

  test('Ok exposes its value', () {
    expect(ok.isOk, isTrue);
    expect(ok.valueOrNull, 2);
    expect(ok.failureOrNull, isNull);
    expect(ok.toString(), 'Ok(2)');
  });

  test('Err exposes its failure', () {
    expect(err.isOk, isFalse);
    expect(err.valueOrNull, isNull);
    expect(err.failureOrNull, isA<NetworkFailure>());
    expect(err.toString(), startsWith('Err('));
  });

  test('map transforms Ok and keeps Err', () {
    expect(ok.map((v) => v * 10), const Ok<int, Failure>(20));
    expect(err.map((v) => v * 10), err);
  });

  test('has value semantics', () {
    expect(ok, const Ok<int, Failure>(2));
    expect(ok.hashCode, const Ok<int, Failure>(2).hashCode);
    expect(ok, isNot(const Ok<int, Failure>(3)));
    expect(err, const Err<int, Failure>(NetworkFailure()));
    expect(err.hashCode, const Err<int, Failure>(NetworkFailure()).hashCode);
    expect(err, isNot(const Err<int, Failure>(CancelledFailure())));
    expect(ok, isNot(err));
  });

  test('failures can be built at runtime', () {
    // Tear-offs force non-const calls, which coverage counts.
    final builders = <Failure Function()>[
      NetworkFailure.new,
      CancelledFailure.new,
      UnauthorizedFailure.new,
      NotFoundFailure.new,
      BankRateLimitedFailure.new,
      BankUnavailableFailure.new,
      BankConsentFailure.new,
      BankNotConfiguredFailure.new,
      InvalidSplitFailure.new,
    ];
    expect([
      for (final build in builders) build(),
    ], everyElement(isA<Failure>()));
  });

  test('failures are constant and describe themselves', () {
    expect(const NetworkFailure(), same(const NetworkFailure()));
    expect(const CancelledFailure(), isA<Failure>());
    expect(const UnauthorizedFailure(), isA<Failure>());
    expect(const NotFoundFailure(), isA<Failure>());
    const unexpected = UnexpectedFailure('boom');
    expect(unexpected.error, 'boom');
    expect(unexpected.toString(), 'UnexpectedFailure(boom)');
  });
}
