import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_blur.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('figures blur while a bank sync runs, then sharpen', (
    tester,
  ) async {
    await tester.pumpApp(const Scaffold(body: BankSyncBlur(child: Text('42'))));
    expect(find.byType(ImageFiltered), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.text('42')),
    );
    final done = Completer<int>();
    final running = container
        .read(bankSyncsRunningProvider.notifier)
        .track(() => done.future);
    await tester.pumpAndSettle();
    expect(container.read(bankSyncsRunningProvider), 1);
    expect(find.byType(ImageFiltered), findsOneWidget);

    done.complete(7);
    expect(await running, 7);
    await tester.pumpAndSettle();
    expect(container.read(bankSyncsRunningProvider), 0);
    expect(find.byType(ImageFiltered), findsNothing);
  });

  testWidgets('a failed sync stops the blur too', (tester) async {
    await tester.pumpApp(const Scaffold(body: BankSyncBlur(child: Text('42'))));
    final container = ProviderScope.containerOf(
      tester.element(find.text('42')),
    );
    await expectLater(
      container
          .read(bankSyncsRunningProvider.notifier)
          .track<void>(() => Future.error(StateError('offline'))),
      throwsStateError,
    );
    await tester.pumpAndSettle();
    expect(container.read(bankSyncsRunningProvider), 0);
    expect(find.byType(ImageFiltered), findsNothing);
  });
}
