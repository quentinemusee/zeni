import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'tolerant_goldens.dart';

void main() {
  test(
    'accepts a line a pixel higher or lower, not a line that moved',
    () async {
      final reference = await _page(lineAt: 40);

      Future<bool> alike(Future<Uint8List> page) async =>
          await TolerantComparator.differingShare(await page, reference) <=
          TolerantComparator.share;

      expect(await alike(_page(lineAt: 40)), isTrue);
      expect(await alike(_page(lineAt: 38)), isTrue);
      expect(await alike(_page(lineAt: 42)), isTrue);
      expect(await alike(_page(lineAt: 48)), isFalse);
      expect(await alike(_page(lineAt: 40, color: 0xFFFF0000)), isFalse);
      expect(await alike(_page(lineAt: 40, height: 208)), isFalse);
    },
  );
}

/// A white page with a line of black blocks, as words are.
Future<Uint8List> _page({
  required double lineAt,
  int color = 0xFF000000,
  int height = 200,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
  final ink = ui.Paint()..color = ui.Color(color);
  for (var x = 10.0; x < 190; x += 45) {
    canvas.drawRect(ui.Rect.fromLTWH(x, lineAt, 35, 20), ink);
  }
  final image = await recorder.endRecording().toImage(200, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
