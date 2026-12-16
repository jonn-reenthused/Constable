import 'dart:collection';
import 'dart:ui' as ui;

import 'package:constable_core/constable_core.dart';
import 'package:flutter/foundation.dart';

/// Converts pixel buffers to GPU images asynchronously and caches them.
/// `get` returns null until the image is ready, then notifies listeners.
class RasterCache extends ChangeNotifier {
  final int capacity;
  final LinkedHashMap<Object, ui.Image?> _images = LinkedHashMap();
  final Set<Object> _pending = {};

  RasterCache({this.capacity = 64});

  ui.Image? get(Object key, PixelBuffer Function() build) {
    if (_images.containsKey(key)) {
      final img = _images.remove(key);
      _images[key] = img;
      return img;
    }
    if (_pending.add(key)) {
      final buf = build();
      if (buf.width == 0 || buf.height == 0) {
        _pending.remove(key);
        return null;
      }
      ui.decodeImageFromPixels(buf.toPremultipliedRgbaBytes(), buf.width, buf.height, ui.PixelFormat.rgba8888, (img) {
        _pending.remove(key);
        _images[key] = img;
        while (_images.length > capacity) {
          final k = _images.keys.first;
          _images.remove(k)?.dispose();
        }
        notifyListeners();
      });
    }
    return null;
  }

  /// A coloured image of a mask cropped to its bounds.
  ui.Image? mask(Mask m, int color, IRect bounds) => get(_MaskKey(m, color), () {
        final buf = PixelBuffer(bounds.width, bounds.height);
        for (var y = 0; y < bounds.height; y++) {
          for (var x = 0; x < bounds.width; x++) {
            if (m.contains(bounds.left + x, bounds.top + y)) buf.data[y * bounds.width + x] = color;
          }
        }
        return buf;
      });

  @override
  void dispose() {
    for (final i in _images.values) {
      i?.dispose();
    }
    super.dispose();
  }
}

class _MaskKey {
  final Mask mask;
  final int color;
  _MaskKey(this.mask, this.color);
  @override
  bool operator ==(Object other) => other is _MaskKey && identical(other.mask, mask) && other.color == color;
  @override
  int get hashCode => Object.hash(identityHashCode(mask), color);
}

/// Boundary segments of a mask (cached by identity) used for marching ants.
class MaskOutline {
  static final Expando<List<int>> _cache = Expando();

  /// Flat list of unit edges: x0, y0, x1, y1, ...
  static List<int> edges(Mask m) => _cache[m] ??= _compute(m);

  static List<int> _compute(Mask m) {
    final out = <int>[];
    final b = m.bounds;
    for (var y = b.top; y < b.bottom; y++) {
      for (var x = b.left; x < b.right; x++) {
        if (!m.contains(x, y)) continue;
        if (!m.contains(x, y - 1)) out.addAll([x, y, x + 1, y]);
        if (!m.contains(x, y + 1)) out.addAll([x, y + 1, x + 1, y + 1]);
        if (!m.contains(x - 1, y)) out.addAll([x, y, x, y + 1]);
        if (!m.contains(x + 1, y)) out.addAll([x + 1, y, x + 1, y + 1]);
      }
    }
    return out;
  }
}
