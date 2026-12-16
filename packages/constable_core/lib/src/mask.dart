import 'dart:typed_data';

import 'geometry.dart';

enum MaskOp { replace, add, subtract, intersect }

MaskOp maskOpFromName(String? name) => switch (name) {
      'add' => MaskOp.add,
      'subtract' => MaskOp.subtract,
      'intersect' => MaskOp.intersect,
      _ => MaskOp.replace,
    };

/// A canvas-sized 8-bit coverage mask. Used for selections and as the output
/// of raster kernels. Any non-zero value counts as "inside".
class Mask {
  final int width, height;
  final Uint8List data;

  Mask(this.width, this.height, [Uint8List? data])
      : data = data ?? Uint8List(width * height);

  factory Mask.full(int width, int height) =>
      Mask(width, height, Uint8List(width * height)..fillRange(0, width * height, 255));

  bool inBounds(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;

  bool contains(int x, int y) => inBounds(x, y) && data[y * width + x] != 0;

  int get(int x, int y) => inBounds(x, y) ? data[y * width + x] : 0;

  void set(int x, int y, [int v = 255]) {
    if (inBounds(x, y)) data[y * width + x] = v;
  }

  void fillRect(IRect r, [int v = 255]) {
    final c = r.intersect(IRect(0, 0, width, height));
    for (var y = c.top; y < c.bottom; y++) {
      data.fillRange(y * width + c.left, y * width + c.right, v);
    }
  }

  bool get isEmpty {
    for (final v in data) {
      if (v != 0) return false;
    }
    return true;
  }

  int get count {
    var n = 0;
    for (final v in data) {
      if (v != 0) n++;
    }
    return n;
  }

  IRect get bounds {
    var minX = width, minY = height, maxX = -1, maxY = -1;
    for (var y = 0; y < height; y++) {
      final row = y * width;
      for (var x = 0; x < width; x++) {
        if (data[row + x] != 0) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          maxY = y;
        }
      }
    }
    return maxX < 0 ? IRect.empty : IRect(minX, minY, maxX + 1, maxY + 1);
  }

  Mask clone() => Mask(width, height, Uint8List.fromList(data));

  Mask inverted() {
    final out = Mask(width, height);
    for (var i = 0; i < data.length; i++) {
      out.data[i] = data[i] == 0 ? 255 : 0;
    }
    return out;
  }

  /// Returns a new mask shifted by [dx], [dy].
  Mask translated(int dx, int dy) {
    final out = Mask(width, height);
    for (var y = 0; y < height; y++) {
      final sy = y - dy;
      if (sy < 0 || sy >= height) continue;
      for (var x = 0; x < width; x++) {
        final sx = x - dx;
        if (sx >= 0 && sx < width) out.data[y * width + x] = data[sy * width + sx];
      }
    }
    return out;
  }

  /// Combines [other] into a copy of this mask using [op].
  Mask combine(Mask other, MaskOp op) {
    assert(other.width == width && other.height == height);
    final out = Mask(width, height);
    for (var i = 0; i < data.length; i++) {
      final a = data[i] != 0, b = other.data[i] != 0;
      final v = switch (op) {
        MaskOp.replace => b,
        MaskOp.add => a || b,
        MaskOp.subtract => a && !b,
        MaskOp.intersect => a && b,
      };
      out.data[i] = v ? 255 : 0;
    }
    return out;
  }
}
