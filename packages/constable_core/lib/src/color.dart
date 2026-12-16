/// Colours are stored as non-premultiplied 32-bit integers in 0xAARRGGBB order.
abstract final class Rgba {
  static const int transparent = 0x00000000;
  static const int black = 0xFF000000;
  static const int white = 0xFFFFFFFF;

  static int a(int c) => (c >> 24) & 0xFF;
  static int r(int c) => (c >> 16) & 0xFF;
  static int g(int c) => (c >> 8) & 0xFF;
  static int b(int c) => c & 0xFF;

  static int fromArgb(int a, int r, int g, int b) =>
      ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  static int withAlpha(int c, int a) => (c & 0x00FFFFFF) | ((a & 0xFF) << 24);

  /// Source-over blend of [src] onto [dst] with an extra [opacity] (0..255).
  static int blend(int dst, int src, [int opacity = 255]) {
    var sa = a(src);
    if (opacity != 255) sa = (sa * opacity + 127) ~/ 255;
    if (sa == 0) return dst;
    if (sa == 255) return src | 0xFF000000;
    final da = a(dst);
    if (da == 0) return withAlpha(src, sa);
    final outA = sa + (da * (255 - sa) + 127) ~/ 255;
    int ch(int s, int d) =>
        ((s * sa * 255 + d * da * (255 - sa)) / (outA * 255)).round();
    return fromArgb(outA, ch(r(src), r(dst)), ch(g(src), g(dst)),
        ch(b(src), b(dst)));
  }

  /// Distance between two colours in 0..1, including alpha.
  static double distance(int c1, int c2) {
    if (c1 == c2) return 0;
    final a1 = a(c1), a2 = a(c2);
    if (a1 == 0 && a2 == 0) return 0;
    final dr = r(c1) - r(c2), dg = g(c1) - g(c2), db = b(c1) - b(c2);
    final da = a1 - a2;
    final rgb = (dr.abs() + dg.abs() + db.abs()) / (3 * 255);
    final alpha = da.abs() / 255;
    return rgb > alpha ? rgb : alpha;
  }

  /// Tints [c] towards [tint] by [amount] (0..1), keeping alpha.
  static int tint(int c, int tint, double amount) {
    int mix(int x, int y) => (x + (y - x) * amount).round().clamp(0, 255);
    return fromArgb(a(c), mix(r(c), r(tint)), mix(g(c), g(tint)),
        mix(b(c), b(tint)));
  }

  static String toHex(int c) =>
      '#${(c & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

  static int? parseHex(String s) {
    var h = s.trim();
    if (h.startsWith('#')) h = h.substring(1);
    if (h.length == 6) h = 'FF$h';
    if (h.length != 8) return null;
    return int.tryParse(h, radix: 16);
  }
}
