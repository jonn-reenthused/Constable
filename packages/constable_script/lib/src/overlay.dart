import 'package:constable_core/constable_core.dart';

import 'script_value.dart';

/// Overlay primitives in canvas pixel coordinates. Strokes are drawn one
/// screen pixel wide regardless of zoom.
sealed class OverlayItem {
  final int color;
  final bool below;
  const OverlayItem(this.color, this.below);

  static OverlayItem? fromScript(Map<Object?, Object?> m) {
    final color = m.intOr('color', 0xFF00A0FF);
    final below = m['z'] == 'below';
    double n(String k) => m.numOr(k, 0);
    switch (m['type']) {
      case 'line':
        return OverlayLine(n('x0'), n('y0'), n('x1'), n('y1'), color, below, dashed: m.boolOr('dashed', false));
      case 'rect':
        return OverlayRect(n('x'), n('y'), n('w'), n('h'), color, below,
            fill: m.boolOr('fill', false), dashed: m.boolOr('dashed', false));
      case 'ellipse':
        return OverlayEllipse(n('x'), n('y'), n('w'), n('h'), color, below);
      case 'polyline':
        final pts = (m['points'] as List? ?? const []).whereType<num>().map((e) => e.toDouble()).toList();
        return OverlayPolyline(pts, color, below,
            closed: m.boolOr('closed', false), dashed: m.boolOr('dashed', false));
      case 'handle':
        return OverlayHandle(n('x'), n('y'), color, below,
            size: m.numOr('size', 6), shape: m.strOr('shape', 'square')!, filled: m.boolOr('filled', false));
      case 'mask':
        final mask = m['mask'];
        if (mask is! HostObject || mask.value is! Mask) return null;
        return OverlayMask(mask.value as Mask, color, below, outline: m.boolOr('outline', false));
      case 'image':
        final img = m['image'];
        if (img is! HostObject || img.value is! PixelBuffer) return null;
        return OverlayImage(img.value as PixelBuffer, m.intOr('x', 0), m.intOr('y', 0), below,
            opacity: m.numOr('opacity', 1).clamp(0, 1).toDouble());
      case 'frame':
        return OverlayFrame(m.intOr('frame', 1) - 1, below,
            opacity: m.numOr('opacity', 0.3).clamp(0, 1).toDouble(),
            tint: m['tint'] as int?);
      case 'grid':
        return OverlayGrid(m.intOr('w', 8), m.intOr('h', 8), m.intOr('offsetX', 0), m.intOr('offsetY', 0),
            color, below, minZoom: m.numOr('minZoom', 0));
      case 'text':
        return OverlayText(n('x'), n('y'), m.strOr('text', '')!, color, below);
    }
    return null;
  }
}

class OverlayLine extends OverlayItem {
  final double x0, y0, x1, y1;
  final bool dashed;
  const OverlayLine(this.x0, this.y0, this.x1, this.y1, super.color, super.below, {this.dashed = false});
}

class OverlayRect extends OverlayItem {
  final double x, y, w, h;
  final bool fill, dashed;
  const OverlayRect(this.x, this.y, this.w, this.h, super.color, super.below,
      {this.fill = false, this.dashed = false});
}

class OverlayEllipse extends OverlayItem {
  final double x, y, w, h;
  const OverlayEllipse(this.x, this.y, this.w, this.h, super.color, super.below);
}

class OverlayPolyline extends OverlayItem {
  final List<double> points;
  final bool closed, dashed;
  const OverlayPolyline(this.points, super.color, super.below, {this.closed = false, this.dashed = false});
}

class OverlayHandle extends OverlayItem {
  final double x, y, size;
  final String shape;
  final bool filled;
  const OverlayHandle(this.x, this.y, super.color, super.below,
      {this.size = 6, this.shape = 'square', this.filled = false});
}

/// Fills mask pixels with [color] (a preview), or outlines it with ants.
class OverlayMask extends OverlayItem {
  final Mask mask;
  final bool outline;
  const OverlayMask(this.mask, super.color, super.below, {this.outline = false});
}

class OverlayImage extends OverlayItem {
  final PixelBuffer image;
  final int x, y;
  final double opacity;
  const OverlayImage(this.image, this.x, this.y, bool below, {this.opacity = 1}) : super(0, below);
}

/// Composite of another frame of the document (onion skin).
class OverlayFrame extends OverlayItem {
  final int frameIndex;
  final double opacity;
  final int? tint;
  const OverlayFrame(this.frameIndex, bool below, {this.opacity = 0.3, this.tint}) : super(0, below);
}

class OverlayGrid extends OverlayItem {
  final int w, h, offsetX, offsetY;
  final double minZoom;
  const OverlayGrid(this.w, this.h, this.offsetX, this.offsetY, super.color, super.below, {this.minZoom = 0});
}

class OverlayText extends OverlayItem {
  final double x, y;
  final String text;
  const OverlayText(this.x, this.y, this.text, super.color, super.below);
}
