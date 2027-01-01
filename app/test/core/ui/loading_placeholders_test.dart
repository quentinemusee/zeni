import 'dart:async';
import 'dart:ui' show ClipOp;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/core/ui/loading_placeholders.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/bank_syncs_running.dart';

import '../../helpers/pump_app.dart';

/// How many rounded blocks the page draws.
int _blocks(WidgetTester tester) {
  final canvas = _Recorder();
  final context = _Context(canvas);
  tester
      .renderObject(
        find.descendant(
          of: find.byType(LoadingPlaceholders),
          matching: find.byWidgetPredicate(
            (widget) => '${widget.runtimeType}' == '_Blocks',
          ),
        ),
      )
      .paint(context, Offset.zero);
  return canvas.blocks;
}

void main() {
  testWidgets('every text has its block while the page fetches', (
    tester,
  ) async {
    final fetched = Completer<void>();
    await tester.pumpApp(
      Material(
        child: RefreshPlaceholders(
          onRefresh: () => fetched.future,
          child: ListView(
            children: const [
              SectionHeader(title: 'Accounts'),
              ListTile(title: Text('Current account'), trailing: Text('42')),
              Offstage(child: Text('Hidden')),
            ],
          ),
        ),
      ),
    );
    expect(_blocks(tester), 0);

    await tester.fling(find.text('42'), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    // The name and the amount; neither the title of the section, nor what
    // is not shown.
    expect(_blocks(tester), 2);
    // The light keeps moving.
    expect(tester.binding.hasScheduledFrame, isTrue);

    fetched.complete();
    await tester.pumpAndSettle();
    expect(_blocks(tester), 0);
  });

  testWidgets('a bank sync started elsewhere shows them too', (tester) async {
    await tester.pumpApp(
      RefreshPlaceholders(
        onRefresh: () async {},
        child: ListView(children: const [Text('42')]),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('42')),
    );
    final done = Completer<int>();
    final running = container
        .read(bankSyncsRunningProvider.notifier)
        .track(() => done.future);
    await tester.pump();
    expect(_blocks(tester), 1);
    done.complete(1);
    await running;
    await tester.pumpAndSettle();
    expect(_blocks(tester), 0);
    expect(container.read(bankSyncsRunningProvider), 0);
  });

  testWidgets('the blocks stay still for who turned animations off', (
    tester,
  ) async {
    await tester.pumpApp(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: LoadingPlaceholders(active: true, child: Text('42')),
      ),
    );
    await tester.pump();
    expect(_blocks(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a block stands for what has no text yet', (tester) async {
    await tester.pumpApp(const Center(child: PlaceholderBlock(width: 80)));
    expect(_blocks(tester), 1);
    expect(tester.getSize(find.byType(PlaceholderBlock)), const Size(80, 16));
  });
}

class _Context extends Fake implements PaintingContext {
  new(this.canvas);

  @override
  final Canvas canvas;

  @override
  void paintChild(RenderObject child, Offset offset) {}
}

/// Counts the rounded rectangles drawn, and ignores the rest.
class _Recorder extends Fake implements Canvas {
  int blocks = 0;

  @override
  void drawRRect(RRect rrect, Paint paint) => blocks++;

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void translate(double dx, double dy) {}

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = ClipOp.intersect,
    bool doAntiAlias = true,
  }) {}

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) {}

  @override
  void drawRect(Rect rect, Paint paint) {}
}
