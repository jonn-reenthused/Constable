import 'dart:async';
import 'dart:ui' as ui;

import 'package:constable_core/constable_core.dart';
import 'package:flutter/widgets.dart';

/// Per-document view state and the cached composite image.
class DocumentView extends ChangeNotifier {
  final Document doc;

  /// Renders text-layer specs into pixels for compositing. May return null
  /// while a raster is being prepared (the caller re-invalidates then).
  final PixelBuffer? Function(TextSpec spec)? textRasterizer;
  double zoom = 8;
  Offset pan = Offset.zero;
  bool fitted = false;
  ui.Image? image;
  ui.Image? _pending;
  bool _dirty = true;
  bool _rendering = false;
  Offset? cursor;
  int version = 0;

  DocumentView(this.doc, {this.textRasterizer}) {
    doc.addListener(_onChange);
    invalidate();
  }

  void _onChange(DocumentChange c) {
    if (c is PixelsChanged || c is StructureChanged || c is ActiveChanged || c is HistoryChanged) {
      invalidate();
    }
    notifyListeners();
  }

  void invalidate() {
    version++;
    _dirty = true;
    _render();
  }

  void _render() {
    if (_rendering || !_dirty) return;
    _rendering = true;
    _dirty = false;
    final buf = doc.composite(
        vectorRasterizer: Kernels.rasterizePath, textRasterizer: textRasterizer);
    ui.decodeImageFromPixels(buf.toPremultipliedRgbaBytes(), buf.width, buf.height, ui.PixelFormat.rgba8888, (img) {
      _pending?.dispose();
      final old = image;
      image = img;
      _pending = null;
      scheduleMicrotask(() => old?.dispose());
      _rendering = false;
      notifyListeners();
      if (_dirty) _render();
    });
  }

  void setZoom(double z, {Offset? focus, Size? viewport}) {
    final nz = z.clamp(0.25, 128.0);
    if (focus != null) {
      final docPoint = (focus - pan) / zoom;
      pan = focus - docPoint * nz;
    }
    zoom = nz;
    fitted = true;
    notifyListeners();
  }

  void fit(Size viewport) {
    final z = (0.85 * (viewport.width / doc.width < viewport.height / doc.height
            ? viewport.width / doc.width
            : viewport.height / doc.height))
        .clamp(0.25, 64.0);
    zoom = z >= 1 ? z.floorToDouble() : z;
    pan = Offset((viewport.width - doc.width * zoom) / 2, (viewport.height - doc.height * zoom) / 2);
    fitted = true;
    notifyListeners();
  }

  Offset toCanvas(Offset local) => (local - pan) / zoom;

  @override
  void dispose() {
    doc.removeListener(_onChange);
    image?.dispose();
    super.dispose();
  }
}
