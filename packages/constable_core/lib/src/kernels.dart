import 'dart:math' as math;
import 'dart:typed_data';

import 'color.dart';
import 'geometry.dart';
import 'mask.dart';
import 'pixel_buffer.dart';
import 'tiled_image.dart';
import 'vector.dart';

/// Integer point.
typedef IPoint = ({int x, int y});

/// Fast raster primitives exposed to plugins. Kernels return point lists or
/// [Mask]es; [paintMask] / [paintPoints] apply them to an image.
abstract final class Kernels {
  /// Bresenham line including both end points.
  static List<IPoint> line(int x0, int y0, int x1, int y1) {
    final out = <IPoint>[];
    final dx = (x1 - x0).abs(), dy = -(y1 - y0).abs();
    final sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
    var err = dx + dy;
    var x = x0, y = y0;
    while (true) {
      out.add((x: x, y: y));
      if (x == x1 && y == y1) break;
      final e2 = 2 * err;
      if (e2 >= dy) {
        err += dy;
        x += sx;
      }
      if (e2 <= dx) {
        err += dx;
        y += sy;
      }
    }
    return out;
  }

  /// Removes "L" corners from a 1px stroke (pixel-perfect drawing).
  static List<IPoint> pixelPerfect(List<IPoint> pts) {
    if (pts.length < 3) return List.of(pts);
    final out = <IPoint>[pts.first];
    for (var i = 1; i < pts.length - 1; i++) {
      final prev = out.last, cur = pts[i], next = pts[i + 1];
      final isCorner = (prev.x == cur.x || prev.y == cur.y) &&
          (next.x == cur.x || next.y == cur.y) &&
          prev.x != next.x &&
          prev.y != next.y;
      if (!isCorner) out.add(cur);
    }
    out.add(pts.last);
    return out;
  }

  /// A brush footprint centred on (0,0) as a list of offsets.
  static List<IPoint> brushShape(String shape, int size) {
    size = size.clamp(1, 256);
    final out = <IPoint>[];
    final r = size / 2;
    final lo = -(size - 1) ~/ 2;
    for (var y = lo; y < lo + size; y++) {
      for (var x = lo; x < lo + size; x++) {
        final cx = x - lo - r + 0.5, cy = y - lo - r + 0.5;
        final inside = switch (shape) {
          'circle' => size <= 2 || cx * cx + cy * cy <= r * r + (size <= 4 ? 0.5 : 0.0),
          'diamond' => cx.abs() + cy.abs() <= r,
          'hline' => y == lo + size ~/ 2,
          'vline' => x == lo + size ~/ 2,
          'slash' => x - lo == size - 1 - (y - lo),
          'backslash' => x - lo == y - lo,
          _ => true,
        };
        if (inside) out.add((x: x, y: y));
      }
    }
    return out;
  }

  /// Stamps [shape] offsets at each point of [pts], producing a mask.
  static Mask stampPoints(int width, int height, List<IPoint> pts, List<IPoint> shape) {
    final m = Mask(width, height);
    for (final p in pts) {
      for (final o in shape) {
        m.set(p.x + o.x, p.y + o.y);
      }
    }
    return m;
  }

  static Mask pointsMask(int width, int height, List<IPoint> pts) {
    final m = Mask(width, height);
    for (final p in pts) {
      m.set(p.x, p.y);
    }
    return m;
  }

  static Mask rect(int width, int height, int x0, int y0, int x1, int y1,
      {bool filled = false, int thickness = 1}) {
    final m = Mask(width, height);
    final l = math.min(x0, x1), r = math.max(x0, x1);
    final t = math.min(y0, y1), b = math.max(y0, y1);
    if (filled) {
      m.fillRect(IRect(l, t, r + 1, b + 1));
      return m;
    }
    for (var i = 0; i < thickness; i++) {
      if (l + i > r - i || t + i > b - i) break;
      m.fillRect(IRect(l + i, t + i, r - i + 1, t + i + 1));
      m.fillRect(IRect(l + i, b - i, r - i + 1, b - i + 1));
      m.fillRect(IRect(l + i, t + i, l + i + 1, b - i + 1));
      m.fillRect(IRect(r - i, t + i, r - i + 1, b - i + 1));
    }
    return m;
  }

  /// Aliased ellipse inscribed in the given box (inclusive corners).
  static Mask ellipse(int width, int height, int x0, int y0, int x1, int y1,
      {bool filled = false, int thickness = 1}) {
    final m = Mask(width, height);
    final l = math.min(x0, x1), r = math.max(x0, x1);
    final t = math.min(y0, y1), b = math.max(y0, y1);
    final filledMask = _ellipseFill(width, height, l, t, r, b);
    if (filled) return filledMask;
    final inner = (r - l + 1 > 2 * thickness && b - t + 1 > 2 * thickness)
        ? _ellipseFill(width, height, l + thickness, t + thickness, r - thickness, b - thickness)
        : Mask(width, height);
    for (var i = 0; i < m.data.length; i++) {
      m.data[i] = filledMask.data[i] != 0 && inner.data[i] == 0 ? 255 : 0;
    }
    return m;
  }

  static Mask _ellipseFill(int width, int height, int l, int t, int r, int b) {
    final m = Mask(width, height);
    final cx = (l + r + 1) / 2, cy = (t + b + 1) / 2;
    final rx = (r - l + 1) / 2, ry = (b - t + 1) / 2;
    for (var y = t; y <= b; y++) {
      final dy = (y + 0.5 - cy) / ry;
      final span = 1 - dy * dy;
      if (span < 0) continue;
      final half = rx * math.sqrt(span);
      final xs = (cx - half).round(), xe = (cx + half).round();
      if (xe > xs) {
        m.fillRect(IRect(xs, y, xe, y + 1));
      } else {
        m.set(cx.floor(), y);
      }
    }
    return m;
  }

  /// Even-odd scanline polygon fill.
  static Mask polygon(int width, int height, List<Point2> pts) {
    final m = Mask(width, height);
    if (pts.length < 3) return m;
    var minY = pts.first.y, maxY = pts.first.y;
    for (final p in pts) {
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    final y0 = math.max(0, minY.floor()), y1 = math.min(height - 1, maxY.ceil());
    final xs = <double>[];
    for (var y = y0; y <= y1; y++) {
      final sy = y + 0.5;
      xs.clear();
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], b = pts[(i + 1) % pts.length];
        if ((a.y <= sy && b.y > sy) || (b.y <= sy && a.y > sy)) {
          xs.add(a.x + (sy - a.y) / (b.y - a.y) * (b.x - a.x));
        }
      }
      xs.sort();
      for (var i = 0; i + 1 < xs.length; i += 2) {
        final xa = (xs[i] - 0.5).ceil(), xb = (xs[i + 1] - 0.5).floor();
        if (xb >= xa) m.fillRect(IRect(xa, y, xb + 1, y + 1));
      }
    }
    return m;
  }

  /// Rasterised outline of a polyline (closed if [closed]).
  static List<IPoint> polyline(List<Point2> pts, {bool closed = false}) {
    final out = <IPoint>[];
    if (pts.isEmpty) return out;
    final n = closed ? pts.length : pts.length - 1;
    if (n <= 0) return [(x: pts.first.x.floor(), y: pts.first.y.floor())];
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      final seg = line(a.x.floor(), a.y.floor(), b.x.floor(), b.y.floor());
      out.addAll(out.isNotEmpty && seg.isNotEmpty && out.last == seg.first ? seg.skip(1) : seg);
    }
    return out;
  }

  /// Flood/colour region. Matches pixels within [tolerance] (0..1) of the
  /// colour at (x, y) in [sample]. Non-contiguous mode selects globally.
  static Mask floodRegion(PixelBuffer sample, int x, int y,
      {double tolerance = 0, bool contiguous = true, bool diagonal = false}) {
    final w = sample.width, h = sample.height;
    final m = Mask(w, h);
    if (!sample.inBounds(x, y)) return m;
    final target = sample.data[y * w + x];
    bool match(int i) {
      final c = sample.data[i];
      return c == target || (tolerance > 0 && Rgba.distance(c, target) <= tolerance);
    }

    if (!contiguous) {
      for (var i = 0; i < sample.data.length; i++) {
        if (match(i)) m.data[i] = 255;
      }
      return m;
    }
    final visited = Uint8List(w * h);
    final stack = <int>[y * w + x];
    visited[y * w + x] = 1;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      if (!match(i)) continue;
      m.data[i] = 255;
      final px = i % w, py = i ~/ w;
      void push(int nx, int ny) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) return;
        final ni = ny * w + nx;
        if (visited[ni] == 0) {
          visited[ni] = 1;
          stack.add(ni);
        }
      }

      push(px + 1, py);
      push(px - 1, py);
      push(px, py + 1);
      push(px, py - 1);
      if (diagonal) {
        push(px + 1, py + 1);
        push(px - 1, py - 1);
        push(px + 1, py - 1);
        push(px - 1, py + 1);
      }
    }
    return m;
  }

  /// Paints [color] into [img] wherever [mask] is set and [clip] (if any) is
  /// set. A transparent colour with [erase] clears pixels; otherwise colours
  /// are blended (or replaced when [replace]).
  static void paintMask(TiledImage img, Mask mask, int color,
      {Mask? clip, bool replace = false}) {
    final b = mask.bounds;
    for (var y = b.top; y < b.bottom; y++) {
      for (var x = b.left; x < b.right; x++) {
        final i = y * mask.width + x;
        if (mask.data[i] == 0) continue;
        if (clip != null && clip.data[i] == 0) continue;
        img.set(x, y, replace ? color : Rgba.blend(img.get(x, y), color));
      }
    }
  }

  /// Flattens a cubic bezier given as 8 coordinates.
  static List<Point2> bezier(List<double> c, [double tolerance = 0.25]) {
    final out = <Point2>[Point2(c[0], c[1])];
    flattenCubic(Point2(c[0], c[1]), Point2(c[2], c[3]), Point2(c[4], c[5]),
        Point2(c[6], c[7]), out, tolerance);
    return out;
  }

  /// Draws a vector path aliased into [target].
  static void rasterizePath(VectorPath path, TiledImage target) {
    final pts = path.flatten();
    if (pts.isEmpty) return;
    final w = target.width, h = target.height;
    if (path.closed && path.fillColor != null && pts.length >= 3) {
      paintMask(target, polygon(w, h, pts), path.fillColor!);
    }
    if (path.strokeColor != null && path.strokeWidth > 0) {
      final line = polyline(pts, closed: path.closed);
      final mask = path.strokeWidth == 1
          ? pointsMask(w, h, pixelPerfect(line))
          : stampPoints(w, h, line, brushShape('circle', path.strokeWidth));
      paintMask(target, mask, path.strokeColor!);
    }
  }

  /// Point-to-path distance used for hit testing vector paths.
  static double distanceToPath(VectorPath path, double x, double y) {
    final pts = path.flatten();
    if (pts.isEmpty) return double.infinity;
    if (pts.length == 1) return math.sqrt(math.pow(pts[0].x - x, 2) + math.pow(pts[0].y - y, 2));
    var best = double.infinity;
    final n = path.closed ? pts.length : pts.length - 1;
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      final dx = b.x - a.x, dy = b.y - a.y;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : ((x - a.x) * dx + (y - a.y) * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final px = a.x + t * dx - x, py = a.y + t * dy - y;
      best = math.min(best, math.sqrt(px * px + py * py));
    }
    if (path.closed && path.fillColor != null && pts.length >= 3) {
      var inside = false;
      for (var i = 0, j = pts.length - 1; i < pts.length; j = i++) {
        if ((pts[i].y > y) != (pts[j].y > y) &&
            x < (pts[j].x - pts[i].x) * (y - pts[i].y) / (pts[j].y - pts[i].y) + pts[i].x) {
          inside = !inside;
        }
      }
      if (inside) return 0;
    }
    return best;
  }
}
