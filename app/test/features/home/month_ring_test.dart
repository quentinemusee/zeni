import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/features/home/presentation/month_ring.dart';

import '../../helpers/pump_app.dart';

/// Turning the ring travels through the month.
void main() {
  const days = 30;

  /// Shows a month of 30 days on the 15th; returns the days looked at.
  Future<List<int>> pumpRing(WidgetTester tester, {int index = 14}) async {
    final seen = <int>[];
    var shown = index;
    await tester.pumpApp(
      Center(
        child: StatefulBuilder(
          builder: (context, setState) => SizedBox.square(
            dimension: 304,
            child: MonthRing(
              days: days,
              today: 14,
              index: shown,
              dayOfMonth: (index) => '${index + 1}',
              shareOf: (index) => (index + 1) / days,
              color: Colors.teal,
              onChanged: (index) {
                seen.add(index);
                setState(() => shown = index);
              },
              semanticLabel: 'The month',
              semanticValueOf: (index) => 'Day ${index + 1}',
              child: const Text('Inside'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return seen;
  }

  /// Where the day at [index] is on the ring, 30 being at the top.
  Offset placeOf(WidgetTester tester, int index) {
    final angle = 2 * pi * (index + 1) / days - pi / 2;
    return tester.getCenter(find.byType(MonthRing)) +
        Offset(cos(angle), sin(angle)) * (304 / 2 - 24);
  }

  testWidgets('the knob follows the finger, day after day', (tester) async {
    final seen = await pumpRing(tester);
    final finger = await tester.startGesture(placeOf(tester, 14));
    for (final index in [15, 16, 17, 16]) {
      await finger.moveTo(placeOf(tester, index));
      await tester.pump();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(seen, [15, 16, 17, 16]);
    expect(find.text('17'), findsOneWidget);
  });

  testWidgets('the ends of the month do not touch each other', (tester) async {
    final seen = await pumpRing(tester, index: 28);
    final finger = await tester.startGesture(placeOf(tester, 28));
    // Past the top, it stays on the last day.
    for (final index in [29, 1, 3]) {
      await finger.moveTo(placeOf(tester, index));
      await tester.pump();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(seen, [29]);
  });

  testWidgets('a tap on the stroke goes there, not one inside', (tester) async {
    final seen = await pumpRing(tester);
    await tester.tapAt(placeOf(tester, 5));
    await tester.pumpAndSettle();
    expect(seen, [5]);
    await tester.tap(find.text('Inside'));
    await tester.pumpAndSettle();
    expect(seen, [5]);
  });

  testWidgets('a screen reader turns it as a slider', (tester) async {
    final seen = await pumpRing(tester);
    final ring = find.semantics.byLabel('The month');
    expect(
      ring,
      isSemantics(
        isSlider: true,
        value: 'Day 15',
        increasedValue: 'Day 16',
        decreasedValue: 'Day 14',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.performAction(ring, SemanticsAction.increase);
    await tester.pumpAndSettle();
    tester.semantics.performAction(ring, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(seen, [15, 14]);
  });

  testWidgets('a month starts and ends for a screen reader too', (
    tester,
  ) async {
    await pumpRing(tester, index: 0);
    expect(
      find.semantics.byLabel('The month'),
      isSemantics(hasIncreaseAction: true, hasDecreaseAction: false),
    );
    await tester.pumpWidget(const SizedBox());
    await pumpRing(tester, index: days - 1);
    expect(
      find.semantics.byLabel('The month'),
      isSemantics(hasIncreaseAction: false, hasDecreaseAction: true),
    );
  });
}
