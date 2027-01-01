import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_veil.dart';

import '../../helpers/paint.dart';
import '../../helpers/pump_app.dart';

Finder _inVeil(Type type) =>
    find.descendant(of: find.byType(BankSyncVeil), matching: find.byType(type));

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.text('42')));

void main() {
  testWidgets('the page is veiled with a wave while a bank sync runs', (
    tester,
  ) async {
    await tester.pumpApp(
      BankSyncRefreshIndicator(
        onRefresh: () async {},
        child: ListView(children: const [Text('42')]),
      ),
    );
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(_inVeil(ImageFiltered), findsNothing);

    final container = _container(tester);
    final done = Completer<int>();
    final running = container
        .read(bankSyncsRunningProvider.notifier)
        .track(() => done.future);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(container.read(bankSyncsRunningProvider), 1);
    expect(_inVeil(ImageFiltered), findsOneWidget);
    expect(_inVeil(CustomPaint), findsOneWidget);
    // Two bands of light, that every phone can show.
    expect(
      _inVeil(CustomPaint),
      paints
        ..clipPath()
        ..rect()
        ..clipPath()
        ..rect(),
    );
    expect(_inVeil(CustomPaint), paints..everything(gradientsFillRectangles));
    // The wave keeps moving.
    await tester.pump(const Duration(milliseconds: 600));
    expect(_inVeil(CustomPaint), findsOneWidget);

    done.complete(7);
    expect(await running, 7);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(container.read(bankSyncsRunningProvider), 0);
    expect(_inVeil(ImageFiltered), findsNothing);
  });

  testWidgets('with animations disabled, the veil is a still blur', (
    tester,
  ) async {
    await tester.pumpApp(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Scaffold(body: BankSyncVeil(child: Text('42'))),
      ),
    );
    final container = _container(tester);
    final done = Completer<void>();
    final running = container
        .read(bankSyncsRunningProvider.notifier)
        .track(() => done.future);
    await tester.pumpAndSettle();
    expect(_inVeil(ImageFiltered), findsOneWidget);
    expect(_inVeil(CustomPaint), findsNothing);

    done.complete();
    await running;
    await tester.pumpAndSettle();
    expect(_inVeil(ImageFiltered), findsNothing);
  });

  testWidgets('a failed sync lifts the veil too', (tester) async {
    await tester.pumpApp(const Scaffold(body: BankSyncVeil(child: Text('42'))));
    final container = _container(tester);
    await expectLater(
      container
          .read(bankSyncsRunningProvider.notifier)
          .track<void>(() => Future.error(StateError('offline'))),
      throwsStateError,
    );
    await tester.pumpAndSettle();
    expect(container.read(bankSyncsRunningProvider), 0);
    expect(_inVeil(ImageFiltered), findsNothing);
  });
}
