import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Compares the screenshots of this test file as an eye does.
///
/// Windows and Linux do not draw the edges of the letters the same way, so
/// that a screenshot taken on one never has the exact pixels of the other.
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
    final (first, second) = (await _blocks(a), await _blocks(b));
    if (first.columns != second.columns ||
        first.means.length != second.means.length) {
      return 1;
    }
    var different = 0;
    for (var i = 0; i < first.means.length; i += 3) {
      for (var channel = i; channel < i + 3; channel++) {
        if ((first.means[channel] - second.means[channel]).abs() > tolerance) {
          different++;
          break;
        }
      }
    }
    return different * 3 / first.means.length;
  }

  /// The mean red, green and blue of each block of a PNG image.
  static Future<({int columns, List<double> means})> _blocks(
    Uint8List png,
  ) async {
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    final (width, height) = (image.width, image.height);
    image.dispose();
    codec.dispose();
    final columns = (width / side).ceil();
    final rows = (height / side).ceil();
    final sums = List.filled(columns * rows * 3, 0);
    final counts = List.filled(columns * rows, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final block = y ~/ side * columns + x ~/ side;
        final pixel = (y * width + x) * 4;
        counts[block]++;
        for (var channel = 0; channel < 3; channel++) {
          sums[block * 3 + channel] += bytes[pixel + channel];
        }
      }
    }
    return (
      columns: columns,
      means: [for (final (i, sum) in sums.indexed) sum / counts[i ~/ 3]],
    );
  }
}
