import 'dart:async';

/// What [combine] makes of the last values of [first] and [second], each
/// time one of them tells a new one, once both have told one.
Stream<R> combineLatest<A, B, R>(
  Stream<A> first,
  Stream<B> second,
  R Function(A first, B second) combine,
) {
  late final StreamController<R> controller;
  final subscriptions = <StreamSubscription<void>>[];
  (A,)? a;
  (B,)? b;
  var open = 2;
  void tell() {
    if ((a, b) case ((final a,), (final b,))) controller.add(combine(a, b));
  }

  void done() {
    if (--open == 0) unawaited(controller.close());
  }

  controller = StreamController<R>(
    onListen: () => subscriptions
      ..add(
        first.listen(
          (value) {
            a = (value,);
            tell();
          },
          onError: controller.addError,
          onDone: done,
        ),
      )
      ..add(
        second.listen(
          (value) {
            b = (value,);
            tell();
          },
          onError: controller.addError,
          onDone: done,
        ),
      ),
    onCancel: () => Future.wait([
      for (final subscription in subscriptions) subscription.cancel(),
    ]),
  );
  return controller.stream;
}
