import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Compares the screenshots of this test file as an eye does.
///
/// Windows and Linux neither draw the edges of the letters nor round the place
/// of a line of text the same way, so that a screenshot taken on one never has
/// the exact pixels of the other.
void useTolerantGoldens() {
  final folder = (goldenFileComparator as LocalFileComparator).basedir;
  goldenFileComparator = TolerantComparator(folder.resolve('test.dart'));
}

/// Compares the mean colors of small blocks: they hardly move when only the
/// edges of the shapes differ, and a lot when a shape moves or changes.
class TolerantComparator extends LocalFileComparator {
  /// Creates the comparator of the images next to a test file.
  new(super.testFile);

  /// The side of a block, in pixels.
  static const side = 8;

  /// How far the mean of a color channel may move in a block, out of 255.
  static const tolerance = 40;

  /// How much higher or lower what a block shows may stand, in pixels.
  static const shift = 2;

  /// The share of the blocks that may differ.
  static const share = 0.005;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final expected = Uint8List.fromList(await getGoldenBytes(golden));
    if (await differingShare(imageBytes, expected) <= share) return true;
    // Fails with the images that show what differs.
    return await super.compare(imageBytes, golden);
  }

  /// The share of the blocks that differ between two PNG images; all of them
  /// when their sizes differ.
  static Future<double> differingShare(Uint8List a, Uint8List b) async {
    final (first, second) = (await _Pixels.of(a), await _Pixels.of(b));
    if (first.width != second.width || first.height != second.height) return 1;
    final offsets = [
      0,
      for (var by = 1; by <= shift; by++) ...[by, -by],
    ];
    var (blocks, different) = (0, 0);
    for (var y = 0; y < first.height; y += side) {
      for (var x = 0; x < first.width; x += side) {
        blocks++;
        final mean = first.mean(x, y);
        if (!offsets.any((by) => _alike(mean, second.mean(x, y + by)))) {
          different++;
        }
      }
    }
    return different / blocks;
  }

  static bool _alike(_Mean a, _Mean b) => [
    a.red - b.red,
    a.green - b.green,
    a.blue - b.blue,
  ].every((gap) => gap.abs() <= tolerance);
}

typedef _Mean = ({double red, double green, double blue});

/// The pixels of an image.
class _Pixels {
  new _(this.width, this.height, this._bytes);

  final int width;
  final int height;
  final Uint8List _bytes;

  static Future<_Pixels> of(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    final pixels = _Pixels._(image.width, image.height, bytes);
    image.dispose();
    codec.dispose();
    return pixels;
  }

  /// The mean color of the block whose top left corner is ([left], [top]).
  _Mean mean(int left, int top) {
    var (red, green, blue, count) = (0, 0, 0, 0);
    final right = math.min(left + TolerantComparator.side, width);
    final bottom = math.min(top + TolerantComparator.side, height);
    for (var y = math.max(top, 0); y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final pixel = (y * width + x) * 4;
        red += _bytes[pixel];
        green += _bytes[pixel + 1];
        blue += _bytes[pixel + 2];
        count++;
      }
    }
    return (red: red / count, green: green / count, blue: blue / count);
  }
}
