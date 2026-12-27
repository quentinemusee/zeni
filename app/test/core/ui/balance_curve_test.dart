import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/ui/balance_curve.dart';

import '../../helpers/paint.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets('a finger that slides reads the days, until it leaves', (
    tester,
  ) async {
    final read = <int?>[];
    await tester.pumpApp(
      BalanceCurve(
        cents: const [10000, 8000, 8000, -500, 25000],
        onRead: read.add,
        semanticLabel: 'Five days',
      ),
    );
    final area = tester.getRect(find.byType(BalanceCurve));
    final finger = await tester.startGesture(area.centerLeft);
    await finger.moveBy(Offset(area.width * 0.26, 0));
    await tester.pump();
    await finger.moveBy(Offset(area.width * 0.24, 0));
    await tester.pump();
    // Too far: the last day is the end of the curve.
    await finger.moveBy(Offset(area.width, 0));
    await tester.pump();
    expect(read, [0, 1, 2, 4]);
    await finger.up();
    await tester.pump();
    expect(read, [0, 1, 2, 4, null]);
    expect(find.bySemanticsLabel('Five days'), findsOneWidget);
  });

  testWidgets('a balance that never moves is a flat line', (tester) async {
    await tester.pumpApp(
      BalanceCurve(
        cents: const [5000, 5000],
        onRead: (_) {},
        semanticLabel: 'Flat',
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('every phone shows what is under the curve', (tester) async {
    await tester.pumpApp(
      BalanceCurve(
        cents: const [10000, 8000, 9000],
        onRead: (_) {},
        semanticLabel: 'Three days',
      ),
    );
    expect(
      find.byType(BalanceCurve),
      paints
        ..clipPath()
        ..rect(),
    );
    expect(
      find.byType(BalanceCurve),
      paints..everything(gradientsFillRectangles),
    );
  });
}
