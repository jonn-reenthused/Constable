import 'dart:async';
import 'dart:math' as math;

import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../document_view.dart';
import 'raster_cache.dart';
import 'schema_form.dart';
import 'text_overlay.dart';

/// The interactive drawing surface for one document.
class CanvasView extends StatefulWidget {
  final AppState app;
  final DocumentView view;
  final bool Function() spaceDown;
  final VoidCallback onInteract;
  const CanvasView({
    super.key,
    required this.app,
    required this.view,
    required this.spaceDown,
    required this.onInteract,
  });

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> {
  final RasterCache _cache = RasterCache(capacity: 48);
  Timer? _antsTimer;
  final ValueNotifier<int> _ants = ValueNotifier(0);
  Offset? _panStart;
  Offset? _panOrigin;
  int? _toolPointer;
  String _button = 'primary';
  ToolEvent? _pendingMove;
  bool _flushScheduled = false;
  Size _size = Size.zero;

  DocumentView get view => widget.view;
  PluginManager get plugins => widget.app.plugins;

  @override
  void initState() {
    super.initState();
    _antsTimer = Timer.periodic(const Duration(milliseconds: 160), (_) {
      if (view.doc.hasSelection || plugins.overlayItems.any((i) => i is OverlayMask && i.outline)) {
        _ants.value = (_ants.value + 1) % 8;
      }
    });
  }

  @override
  void dispose() {
    _antsTimer?.cancel();
    _ants.dispose();
    _cache.dispose();
    super.dispose();
  }

  ToolEvent _event(Offset local, {double pressure = 1, String? button}) {
    final p = view.toCanvas(local);
    final kb = HardwareKeyboard.instance;
    return ToolEvent(
      x: p.dx,
      y: p.dy,
      button: button ?? _button,
      pressure: pressure,
      shift: kb.isShiftPressed,
      ctrl: kb.isControlPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
  }

  void _onDown(PointerDownEvent e) {
    widget.onInteract();
    if (e.buttons & kMiddleMouseButton != 0 || widget.spaceDown()) {
      _panStart = e.localPosition;
      _panOrigin = view.pan;
      return;
    }
    if (_toolPointer != null) return;
    _toolPointer = e.pointer;
    _button = e.buttons & kSecondaryMouseButton != 0 ? 'secondary' : 'primary';
    plugins.pointerDown(_event(e.localPosition, pressure: _pressure(e)));
  }

  double _pressure(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus && e.pressureMax > e.pressureMin
          ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)).clamp(0.0, 1.0)
          : 1.0;

  void _onMove(PointerMoveEvent e) {
    view.cursor = view.toCanvas(e.localPosition);
    if (_panStart != null) {
      view.pan = _panOrigin! + (e.localPosition - _panStart!);
      widget.app.requestRepaint();
      return;
    }
    if (e.pointer != _toolPointer) return;
    _pendingMove = _event(e.localPosition, pressure: _pressure(e));
    if (!_flushScheduled) {
      _flushScheduled = true;
      SchedulerBinding.instance.scheduleFrameCallback((_) => _flushMove());
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  void _flushMove() {
    _flushScheduled = false;
    final m = _pendingMove;
    _pendingMove = null;
    if (m != null && _toolPointer != null) plugins.pointerMove(m);
  }

  void _onUp(PointerUpEvent e) {
    if (_panStart != null) {
      _panStart = null;
      return;
    }
    if (e.pointer != _toolPointer) return;
    _flushMove();
    _toolPointer = null;
    plugins.pointerUp(_event(e.localPosition));
  }

  void _onCancel(PointerCancelEvent e) {
    _panStart = null;
    if (e.pointer == _toolPointer) {
      _toolPointer = null;
      plugins.cancelTool();
    }
  }

  void _onHover(PointerHoverEvent e) {
    view.cursor = view.toCanvas(e.localPosition);
    plugins.hover(_event(e.localPosition));
    widget.app.requestRepaint();
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      final kb = HardwareKeyboard.instance;
      if (kb.isControlPressed || kb.isMetaPressed || e.kind == PointerDeviceKind.mouse && !kb.isShiftPressed) {
        final factor = math.pow(1.0015, -e.scrollDelta.dy).toDouble();
        view.setZoom(_niceZoom(view.zoom * factor, e.scrollDelta.dy), focus: e.localPosition);
      } else {
        view.pan -= kb.isShiftPressed ? Offset(e.scrollDelta.dy, e.scrollDelta.dx) : e.scrollDelta;
      }
      widget.app.requestRepaint();
      widget.app.requestRepaint();
    }
  }

  double _niceZoom(double z, double direction) {
    if (z < 1) return z;
    const steps = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128];
    if (direction < 0) return steps.firstWhere((s) => s > view.zoom, orElse: () => 128).toDouble();
    return steps.lastWhere((s) => s < view.zoom, orElse: () => 1).toDouble();
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    if (e.scale != 1) {
      view.setZoom(view.zoom * math.pow(e.scale, 0.08), focus: e.localPosition);
    }
    view.pan += e.panDelta;
    widget.app.requestRepaint();
  }

  MouseCursor get _cursor {
    if (widget.spaceDown() || _panStart != null) return SystemMouseCursors.grab;
    return switch (plugins.activeTool?.meta.cursor) {
      'move' => SystemMouseCursors.move,
      'pointer' => SystemMouseCursors.basic,
      'text' => SystemMouseCursors.text,
      _ => SystemMouseCursors.precise,
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, box) {
      _size = box.biggest;
      if (!view.fitted && _size.width > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!view.fitted) view.fit(_size);
        });
      }
      // A pointer that opened a text session never delivers its up to the
      // Listener (the overlay swallows it), so drop the stale tracking.
      if (widget.app.textEdit != null) _toolPointer = null;
      return MouseRegion(
        cursor: _cursor,
        onExit: (_) {
          view.cursor = null;
          widget.app.requestRepaint();
        },
        child: Stack(children: [
          Listener(
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onCancel,
            onPointerHover: _onHover,
            onPointerSignal: _onSignal,
            onPointerPanZoomUpdate: _onPanZoomUpdate,
            child: ClipRect(
              child: CustomPaint(
                size: _size,
                painter: _CanvasPainter(
                  view: view,
                  plugins: plugins,
                  cache: _cache,
                  ants: _ants,
                  repaint: Listenable.merge([widget.app.repaint, view, _cache, _ants]),
                  background: Theme.of(context).colorScheme.surfaceContainerLowest,
                ),
              ),
            ),
          ),
          // Above the Listener: while a text session is open, taps in the
          // overlay must not reach tool pointer dispatch.
          if (widget.app.textEdit != null)
            ListenableBuilder(
              listenable: Listenable.merge([widget.app, view]),
              builder: (_, _) => widget.app.textEdit == null
                  ? const SizedBox.shrink()
                  : TextBoxOverlay(app: widget.app, view: view),
            ),
        ]),
      );
    });
  }
}

class _CanvasPainter extends CustomPainter {
  final DocumentView view;
  final PluginManager plugins;
  final RasterCache cache;
  final ValueNotifier<int> ants;
  final Color background;

  _CanvasPainter({
    required this.view,
    required this.plugins,
    required this.cache,
    required this.ants,
    required Listenable repaint,
    required this.background,
  }) : super(repaint: repaint);

  Document get doc => view.doc;
  double get zoom => view.zoom;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final docRect = Rect.fromLTWH(view.pan.dx, view.pan.dy, doc.width * zoom, doc.height * zoom);
    canvas.drawRect(docRect.inflate(1), Paint()..color = Colors.black45);
    _checker(canvas, docRect, size);

    canvas.save();
    canvas.translate(view.pan.dx, view.pan.dy);
    canvas.scale(zoom);
    final items = plugins.overlayItems.toList();
    final visible = Rect.fromLTWH(-view.pan.dx / zoom, -view.pan.dy / zoom, size.width / zoom, size.height / zoom);
    for (final i in items.where((i) => i.below)) {
      _item(canvas, i, visible);
    }
    final img = view.image;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()),
        Paint()..filterQuality = FilterQuality.none,
      );
    }
    for (final i in items.where((i) => !i.below)) {
      _item(canvas, i, visible);
    }
    final sel = doc.selection;
    if (sel != null) _ants(canvas, sel);
    canvas.restore();
  }

  void _checker(Canvas canvas, Rect r, Size size) {
    final clip = r.intersect(Offset.zero & size);
    if (clip.isEmpty) return;
    canvas.save();
    canvas.clipRect(clip);
    const s = 8.0;
    final light = Paint()..color = const Color(0xFFCFCFCF);
    final dark = Paint()..color = const Color(0xFFA8A8A8);
    canvas.drawRect(clip, light);
    final x0 = r.left + ((clip.left - r.left) / s).floor() * s;
    final y0 = r.top + ((clip.top - r.top) / s).floor() * s;
    for (var y = y0; y < clip.bottom; y += s) {
      for (var x = x0; x < clip.right; x += s) {
        if ((((x - r.left) / s).round() + ((y - r.top) / s).round()).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x, y, s, s), dark);
        }
      }
    }
    canvas.restore();
  }

  Paint _stroke(int color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1 / zoom
    ..color = argb(color);

  void _dashedLine(Canvas canvas, Offset a, Offset b, int color) {
    final len = (b - a).distance;
    if (len == 0) return;
    final dash = 4 / zoom;
    final dir = (b - a) / len;
    final on = _stroke(color), off = _stroke(0xFF000000);
    for (var t = 0.0; t < len; t += dash) {
      final end = math.min(t + dash, len);
      canvas.drawLine(a + dir * t, a + dir * end, ((t / dash).floor()).isEven ? on : off);
    }
  }

  void _item(Canvas canvas, OverlayItem item, Rect visible) {
    switch (item) {
      case OverlayLine(:final x0, :final y0, :final x1, :final y1, :final dashed):
        dashed
            ? _dashedLine(canvas, Offset(x0, y0), Offset(x1, y1), item.color)
            : canvas.drawLine(Offset(x0, y0), Offset(x1, y1), _stroke(item.color));
      case OverlayRect(:final x, :final y, :final w, :final h, :final fill, :final dashed):
        final r = Rect.fromLTWH(x, y, w, h);
        if (fill) {
          canvas.drawRect(r, Paint()..color = argb(item.color));
        } else if (dashed) {
          for (final (a, b) in [(r.topLeft, r.topRight), (r.topRight, r.bottomRight), (r.bottomRight, r.bottomLeft), (r.bottomLeft, r.topLeft)]) {
            _dashedLine(canvas, a, b, item.color);
          }
        } else {
          canvas.drawRect(r, _stroke(item.color));
        }
      case OverlayEllipse(:final x, :final y, :final w, :final h):
        canvas.drawOval(Rect.fromLTWH(x, y, w, h), _stroke(0xFF000000)..strokeWidth = 3 / zoom);
        canvas.drawOval(Rect.fromLTWH(x, y, w, h), _stroke(item.color));
      case OverlayPolyline(:final points, :final closed, :final dashed):
        if (points.length < 4) return;
        if (dashed) {
          final n = points.length ~/ 2;
          for (var i = 0; i < (closed ? n : n - 1); i++) {
            final j = (i + 1) % n;
            _dashedLine(canvas, Offset(points[i * 2], points[i * 2 + 1]), Offset(points[j * 2], points[j * 2 + 1]), item.color);
          }
          return;
        }
        final path = Path()..moveTo(points[0], points[1]);
        for (var i = 2; i + 1 < points.length; i += 2) {
          path.lineTo(points[i], points[i + 1]);
        }
        if (closed) path.close();
        canvas.drawPath(path, _stroke(item.color));
      case OverlayHandle(:final x, :final y, :final size, :final shape, :final filled):
        final s = size / zoom;
        final r = Rect.fromCenter(center: Offset(x, y), width: s, height: s);
        final fillPaint = Paint()..color = filled ? argb(item.color) : Colors.white;
        if (shape == 'circle') {
          canvas.drawOval(r, fillPaint);
          canvas.drawOval(r, _stroke(item.color));
        } else {
          canvas.drawRect(r, fillPaint);
          canvas.drawRect(r, _stroke(item.color));
        }
      case OverlayMask(:final mask, :final outline):
        if (mask.width != doc.width || mask.height != doc.height) return;
        if (outline) {
          _ants(canvas, mask);
          return;
        }
        final b = mask.bounds;
        if (b.isEmpty) return;
        final img = cache.mask(mask, item.color, b);
        if (img != null) {
          canvas.drawImage(img, Offset(b.left.toDouble(), b.top.toDouble()), Paint()..filterQuality = FilterQuality.none);
        }
      case OverlayImage(:final image, :final x, :final y, :final opacity):
        final img = cache.get(image, () => image);
        if (img != null) {
          canvas.drawImage(img, Offset(x.toDouble(), y.toDouble()),
              Paint()
                ..filterQuality = FilterQuality.none
                ..color = Color.fromRGBO(0, 0, 0, opacity));
        }
      case OverlayFrame(:final frameIndex, :final opacity, :final tint):
        if (frameIndex < 0 || frameIndex >= doc.frames.length) return;
        final f = doc.frames[frameIndex];
        final img = cache.get('frame:${identityHashCode(doc)}:${f.id}:${view.version}',
            () => doc.composite(
                frameIndex: frameIndex,
                vectorRasterizer: Kernels.rasterizePath,
                textRasterizer: view.textRasterizer));
        if (img != null) {
          final paint = Paint()
            ..filterQuality = FilterQuality.none
            ..color = Color.fromRGBO(0, 0, 0, opacity);
          if (tint != null) paint.colorFilter = ColorFilter.mode(argb(tint).withAlpha(140), BlendMode.srcATop);
          canvas.drawImage(img, Offset.zero, paint);
        }
      case OverlayGrid(:final w, :final h, :final offsetX, :final offsetY, :final minZoom):
        if (zoom < minZoom || w < 1 || h < 1 || w * zoom < 3 || h * zoom < 3) return;
        final p = _stroke(item.color);
        final r = visible.intersect(Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()));
        if (r.isEmpty) return;
        var x = ((r.left - offsetX) / w).floor() * w + offsetX;
        for (; x <= r.right; x += w) {
          if (x >= 0 && x <= doc.width) canvas.drawLine(Offset(x.toDouble(), r.top), Offset(x.toDouble(), r.bottom), p);
        }
        var y = ((r.top - offsetY) / h).floor() * h + offsetY;
        for (; y <= r.bottom; y += h) {
          if (y >= 0 && y <= doc.height) canvas.drawLine(Offset(r.left, y.toDouble()), Offset(r.right, y.toDouble()), p);
        }
      case OverlayText(:final x, :final y, :final text):
        final tp = TextPainter(
          text: TextSpan(text: text, style: TextStyle(color: argb(item.color), fontSize: 12 / zoom)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x, y));
    }
  }

  void _ants(Canvas canvas, Mask m) {
    final e = MaskOutline.edges(m);
    if (e.isEmpty) return;
    final a = Path(), b = Path();
    for (var i = 0; i + 3 < e.length; i += 4) {
      final p = ((e[i] + e[i + 1] + ants.value) ~/ 2).isEven ? a : b;
      p
        ..moveTo(e[i].toDouble(), e[i + 1].toDouble())
        ..lineTo(e[i + 2].toDouble(), e[i + 3].toDouble());
    }
    canvas.drawPath(a, _stroke(0xFFFFFFFF));
    canvas.drawPath(b, _stroke(0xFF000000));
  }

  @override
  bool shouldRepaint(_CanvasPainter old) =>
      old.view != view || old.background != background;
}
