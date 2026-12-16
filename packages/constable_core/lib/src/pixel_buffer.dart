import 'dart:typed_data';

import 'color.dart';
import 'geometry.dart';

/// A flat ARGB pixel buffer.
class PixelBuffer {
  final int width, height;
  final Uint32List data;

  PixelBuffer(this.width, this.height, [Uint32List? data])
      : data = data ?? Uint32List(width * height) {
    assert(this.data.length == width * height);
  }

  bool inBounds(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;

  int get(int x, int y) => inBounds(x, y) ? data[y * width + x] : 0;

  void set(int x, int y, int c) {
    if (inBounds(x, y)) data[y * width + x] = c;
  }

  PixelBuffer clone() => PixelBuffer(width, height, Uint32List.fromList(data));

  PixelBuffer crop(IRect r) {
    final out = PixelBuffer(r.width, r.height);
    for (var y = 0; y < r.height; y++) {
      for (var x = 0; x < r.width; x++) {
        out.data[y * r.width + x] = get(r.left + x, r.top + y);
      }
    }
    return out;
  }

  /// Nearest-neighbour integer upscale.
  PixelBuffer scaled(int factor) {
    if (factor <= 1) return clone();
    final out = PixelBuffer(width * factor, height * factor);
    for (var y = 0; y < out.height; y++) {
      final sy = y ~/ factor;
      for (var x = 0; x < out.width; x++) {
        out.data[y * out.width + x] = data[sy * width + x ~/ factor];
      }
    }
    return out;
  }

  void drawOver(PixelBuffer src, int dx, int dy, [int opacity = 255]) {
    for (var y = 0; y < src.height; y++) {
      final ty = y + dy;
      if (ty < 0 || ty >= height) continue;
      for (var x = 0; x < src.width; x++) {
        final tx = x + dx;
        if (tx < 0 || tx >= width) continue;
        final i = ty * width + tx;
        data[i] = Rgba.blend(data[i], src.data[y * src.width + x], opacity);
      }
    }
  }

  /// Writes `src` through per-channel 256-entry lookup tables, preserving
  /// alpha. [lutG]/[lutB] default to [lutR]. `src` must match this size.
  void applyLut(PixelBuffer src, List<int> lutR,
      [List<int>? lutG, List<int>? lutB]) {
    final g = lutG ?? lutR, b = lutB ?? lutR;
    for (var i = 0; i < data.length; i++) {
      final c = src.data[i];
      data[i] = (c & 0xFF000000) |
          lutR[(c >> 16) & 0xFF] << 16 |
          g[(c >> 8) & 0xFF] << 8 |
          b[c & 0xFF];
    }
  }

  /// Generic n×n convolution of `src` into this buffer with edge clamping.
  /// [divisor] normalizes (0 means "use kernel sum"), [bias] shifts.
  void convolve(PixelBuffer src, List<double> kernel, int n,
      {double divisor = 0, double bias = 0}) {
    final w = src.width, h = src.height, half = n ~/ 2;
    if (divisor == 0) {
      for (final k in kernel) {
        divisor += k;
      }
      if (divisor == 0) divisor = 1;
    }
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
        for (var ky = 0; ky < n; ky++) {
          var sy = y + ky - half;
          if (sy < 0) {
            sy = 0;
          } else if (sy > h - 1) {
            sy = h - 1;
          }
          final srow = sy * w, krow = ky * n;
          for (var kx = 0; kx < n; kx++) {
            var sx = x + kx - half;
            if (sx < 0) {
              sx = 0;
            } else if (sx > w - 1) {
              sx = w - 1;
            }
            final k = kernel[krow + kx], c = src.data[srow + sx];
            r += k * ((c >> 16) & 0xFF);
            g += k * ((c >> 8) & 0xFF);
            b += k * (c & 0xFF);
            a += k * (c >> 24);
          }
        }
        data[y * width + x] = Rgba.fromArgb(
            _u8(a / divisor),
            _u8(r / divisor + bias),
            _u8(g / divisor + bias),
            _u8(b / divisor + bias));
      }
    }
  }

  static int _u8(double v) => v < 0 ? 0 : (v > 255 ? 255 : (v + 0.5).floor());

  /// RGBA8888 bytes (non-premultiplied).
  Uint8List toRgbaBytes() {
    final out = Uint8List(width * height * 4);
    for (var i = 0; i < data.length; i++) {
      final c = data[i];
      final o = i * 4;
      out[o] = (c >> 16) & 0xFF;
      out[o + 1] = (c >> 8) & 0xFF;
      out[o + 2] = c & 0xFF;
      out[o + 3] = (c >> 24) & 0xFF;
    }
    return out;
  }

  /// RGBA8888 bytes with premultiplied alpha.
  Uint8List toPremultipliedRgbaBytes() {
    final out = Uint8List(width * height * 4);
    for (var i = 0; i < data.length; i++) {
      final c = data[i];
      final a = (c >> 24) & 0xFF;
      final o = i * 4;
      if (a == 255) {
        out[o] = (c >> 16) & 0xFF;
        out[o + 1] = (c >> 8) & 0xFF;
        out[o + 2] = c & 0xFF;
      } else if (a != 0) {
        out[o] = (((c >> 16) & 0xFF) * a + 127) ~/ 255;
        out[o + 1] = (((c >> 8) & 0xFF) * a + 127) ~/ 255;
        out[o + 2] = ((c & 0xFF) * a + 127) ~/ 255;
      }
      out[o + 3] = a;
    }
    return out;
  }

  static PixelBuffer fromRgbaBytes(int width, int height, Uint8List bytes) {
    final out = PixelBuffer(width, height);
    for (var i = 0; i < out.data.length; i++) {
      final o = i * 4;
      out.data[i] = Rgba.fromArgb(bytes[o + 3], bytes[o], bytes[o + 1], bytes[o + 2]);
    }
    return out;
  }
}
