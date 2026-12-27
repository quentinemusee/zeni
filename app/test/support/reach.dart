import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What nobody can bring higher once the page in front is scrolled to its end:
/// it stays under the navigation bar of the phone, or under the floating
/// button of the page.
///
/// The page is put back where it was.
Future<List<String>> outOfReach(WidgetTester tester) async {
  final view = tester.view;
  final bar =
      (view.physicalSize.height - view.viewPadding.bottom) /
      view.devicePixelRatio;
  final lists = tester
      .stateList<ScrollableState>(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
            )
            .hitTestable(),
      )
      .map((list) => list.position)
      .toList();
  final before = [for (final position in lists) position.pixels];

  for (final position in lists) {
    // The end of a long list is only known once there.
    while (position.pixels < position.maxScrollExtent) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
    }
  }
  final hidden = [
    for (final text in _texts.hitTestable().evaluate())
      if (_areaOf(text).bottom > bar + 0.5) _nameOf(text),
    for (final button
        in find.byType(FloatingActionButton).hitTestable().evaluate())
      for (final text in _textsAround(button))
        if (_areaOf(button).overlaps(_areaOf(text).deflate(0.5))) _nameOf(text),
  ];

  for (final (index, position) in lists.indexed) {
    position.jumpTo(before[index]);
  }
  await tester.pump();
  return hidden;
}

/// What a finger can tap on the screen, and a keyboard cannot reach; also tells
/// when the key that moves the focus leads to nothing that shows.
Future<List<String>> outOfKeyboardReach(WidgetTester tester) async {
  const closing = {'Scrim', 'Dismiss', 'Dismiss menu'};
  final missed = [
    for (final node in tester.semantics.simulatedAccessibilityTraversal())
      if (node.getSemanticsData() case final data
          when data.hasAction(SemanticsAction.tap) &&
              data.flagsCollection.isFocused == Tristate.none &&
              // The escape key does it too.
              !closing.contains(data.label))
        '"${data.label}${data.tooltip}" for a keyboard',
  ];
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pumpAndSettle();
  final isLost = !keyboardFocusShows();
  // Back to fingers, beside the screen: the highlight goes.
  await tester.tapAt(const Offset(-1, -1));
  await tester.pumpAndSettle();
  return [...missed, if (isLost) 'the focus of a keyboard'];
}

/// Whether what the keys of a keyboard act on shows, at least in part.
bool keyboardFocusShows() {
  final focused = FocusManager.instance.primaryFocus;
  if (focused == null || focused is FocusScopeNode) return false;
  final target = find.byElementPredicate((it) => it == focused.context);
  return const [
    Alignment.center,
    Alignment(0, -0.9),
    Alignment(0, 0.9),
    Alignment(-0.9, 0),
    Alignment(0.9, 0),
  ].any((at) => target.hitTestable(at: at).evaluate().isNotEmpty);
}

/// Letters, icons and fields.
final Finder _texts = find.byWidgetPredicate(
  (widget) => widget is RichText || widget is EditableText,
);

/// The texts of the page where [button] floats, but its own.
Iterable<Element> _textsAround(Element button) {
  final page = button.findAncestorWidgetOfExactType<Scaffold>()!;
  final own = find
      .descendant(of: find.byWidget(button.widget), matching: _texts)
      .evaluate()
      .toSet();
  return find
      .descendant(of: find.byWidget(page), matching: _texts)
      .evaluate()
      .where((text) => !own.contains(text));
}

Rect _areaOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

String _nameOf(Element text) => switch (text.renderObject) {
  final RenderParagraph paragraph =>
    'the end of "${paragraph.text.toPlainText()}"',
  _ => 'a field',
};
