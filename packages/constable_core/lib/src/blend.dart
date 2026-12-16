import 'dart:math' as math;

import 'color.dart';

/// A blend-mode function: composites [src] onto [dst] honouring the source
/// alpha. Colours are 0xAARRGGBB non-premultiplied.
typedef BlendFunc = int Function(int dst, int src);

/// Registry of layer blend modes. Built-ins follow Photoshop's channel
/// formulas; plugins may add more at runtime.
abstract final class BlendModes {
  static BlendFunc _mode(int Function(int s, int d) ch) => (dst, src) {
        final sa = Rgba.a(src);
        if (sa == 0) return dst;
        final da = Rgba.a(dst);
        // Blend the opaque channels. Where dst is transparent the result must
        // fall back to the source colour — channel formulas computed against
        // dst RGB 0 give wrong colours (e.g. multiply -> black). The blend is
        // weighted by dst alpha, matching the PDF/SVG compositing model.
        var r = ch(Rgba.r(src), Rgba.r(dst)),
            g = ch(Rgba.g(src), Rgba.g(dst)),
            b = ch(Rgba.b(src), Rgba.b(dst));
        if (da != 255) {
          r = (r * da + Rgba.r(src) * (255 - da) + 127) ~/ 255;
          g = (g * da + Rgba.g(src) * (255 - da) + 127) ~/ 255;
          b = (b * da + Rgba.b(src) * (255 - da) + 127) ~/ 255;
        }
        final blended = Rgba.withAlpha(Rgba.fromArgb(255, r, g, b), sa);
        return Rgba.blend(dst, blended);
      };

  static int _cl(num v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

  static final Map<String, BlendFunc> _modes = {
    'normal': Rgba.blend,
    'multiply': _mode((s, d) => (s * d + 127) ~/ 255),
    'screen': _mode((s, d) => 255 - ((255 - s) * (255 - d) + 127) ~/ 255),
    'overlay': _mode((s, d) => d < 128
        ? (2 * s * d + 127) ~/ 255
        : 255 - (2 * (255 - s) * (255 - d) + 127) ~/ 255),
    'darken': _mode((s, d) => math.min(s, d)),
    'lighten': _mode((s, d) => math.max(s, d)),
    'difference': _mode((s, d) => (d - s).abs()),
    'addition': _mode((s, d) => math.min(255, d + s)),
    'subtract': _mode((s, d) => math.max(0, d - s)),
    'hardLight': _mode((s, d) => s < 128
        ? (2 * s * d + 127) ~/ 255
        : 255 - (2 * (255 - s) * (255 - d) + 127) ~/ 255),
    'softLight': _mode((s, d) => s <= 128
        ? _cl(d - ((255 - 2 * s) * d * (255 - d)) / 65025)
        : _cl(d + (2 * s - 255) * (math.sqrt(d / 255) * 255 - d) / 255)),
    'dodge': _mode((s, d) => s == 255 ? 255 : math.min(255, (d * 255) ~/ (255 - s))),
    'burn': _mode((s, d) => s == 0 ? 0 : 255 - math.min(255, ((255 - d) * 255) ~/ s)),
  };

  /// Mode names in menu order.
  static List<String> get names => _modes.keys.toList(growable: false);

  /// The blend function for [name], or null if unknown.
  static BlendFunc? mode(String name) => _modes[name];

  static bool isKnown(String name) => _modes.containsKey(name);

  /// Registers (or replaces) a blend mode. 'normal' cannot be replaced.
  static void register(String name, BlendFunc fn) {
    if (name == 'normal') throw ArgumentError('cannot replace the normal blend mode');
    _modes[name] = fn;
  }

  static void unregister(String name) {
    if (name != 'normal') _modes.remove(name);
  }

  /// Composites [src] onto [dst] using [mode] at layer [opacity] (0..255).
  static int apply(BlendFunc mode, int dst, int src, int opacity) {
    var s = src;
    if (opacity != 255) s = Rgba.withAlpha(s, (Rgba.a(s) * opacity + 127) ~/ 255);
    return mode(dst, s);
  }
}
