import 'bitmap_font.dart';
import 'blend.dart';
import 'color.dart';
import 'geometry.dart';
import 'history.dart';
import 'mask.dart';
import 'pixel_buffer.dart';
import 'text_spec.dart';
import 'tiled_image.dart';
import 'vector.dart';

enum LayerType { pixel, vector, text }

class Layer {
  final String id;
  LayerType type;
  String name;
  bool visible;
  bool locked;
  int opacity;
  String blendMode;

  /// Arbitrary plugin-owned key/value data (e.g. a text layer's source
  /// string and parameters). Serialized with the layer.
  Map<String, Object?> meta;

  Layer({
    required this.id,
    required this.name,
    this.type = LayerType.pixel,
    this.visible = true,
    this.locked = false,
    this.opacity = 255,
    this.blendMode = 'normal',
    Map<String, Object?>? meta,
  }) : meta = meta ?? {};

  Layer copyWith({String? id, String? name}) => Layer(
        id: id ?? this.id,
        name: name ?? this.name,
        type: type,
        visible: visible,
        locked: locked,
        opacity: opacity,
        blendMode: blendMode,
        meta: Map.of(meta),
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'visible': visible,
        'locked': locked,
        'opacity': opacity,
        'blend': blendMode,
        if (meta.isNotEmpty) 'meta': meta,
      };

  factory Layer.fromJson(Map<String, Object?> j) => Layer(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Layer',
        type: LayerType.values.byName(j['type'] as String? ?? 'pixel'),
        visible: j['visible'] as bool? ?? true,
        locked: j['locked'] as bool? ?? false,
        opacity: j['opacity'] as int? ?? 255,
        blendMode: j['blend'] as String? ?? 'normal',
        meta: {for (final e in (j['meta'] as Map? ?? const {}).entries) e.key.toString(): e.value},
      );
}

class Frame {
  final String id;
  int duration;
  Frame({required this.id, this.duration = 100});
  Map<String, Object?> toJson() => {'id': id, 'duration': duration};
  factory Frame.fromJson(Map<String, Object?> j) =>
      Frame(id: j['id'] as String, duration: j['duration'] as int? ?? 100);
}

/// Content of one layer in one frame.
class Cel {
  final TiledImage image;
  final List<VectorPath> paths;

  /// Text-layer content: positioned styled runs rendered at composite time.
  TextSpec? text;
  TiledImage? _vectorCache;
  int _vectorVersion = 0;
  int _cacheVersion = -1;

  Cel(int width, int height)
      : image = TiledImage(width, height),
        paths = [];

  Cel._(this.image, this.paths, [this.text]);

  Cel clone() => Cel._(image.clone(), [for (final p in paths) p.clone()], text?.clone());

  int get vectorVersion => _vectorVersion;
  void markVectorsChanged() {
    _vectorVersion++;
    image.markDirty(IRect(0, 0, image.width, image.height));
  }

  /// Raster cache of the vector paths, rebuilt lazily by [rasterizer].
  TiledImage vectorRaster(void Function(VectorPath path, TiledImage target) rasterizer) {
    if (_vectorCache == null || _cacheVersion != _vectorVersion ||
        _vectorCache!.width != image.width || _vectorCache!.height != image.height) {
      final c = TiledImage(image.width, image.height);
      for (final p in paths) {
        rasterizer(p, c);
      }
      _vectorCache = c;
      _cacheVersion = _vectorVersion;
    }
    return _vectorCache!;
  }
}

sealed class DocumentChange {
  const DocumentChange();
}

class PixelsChanged extends DocumentChange {
  const PixelsChanged();
}

class StructureChanged extends DocumentChange {
  const StructureChanged();
}

class SelectionChanged extends DocumentChange {
  const SelectionChanged();
}

class ActiveChanged extends DocumentChange {
  const ActiveChanged();
}

class HistoryChanged extends DocumentChange {
  const HistoryChanged();
}

class Document {
  int _width, _height;
  String name;
  String? path;
  final List<Layer> layers = [];
  final List<Frame> frames = [];
  final Map<String, Cel> _cels = {};
  List<int> palette;
  Mask? _selection;
  int activeLayerIndex = 0;
  int activeFrameIndex = 0;
  int primaryColor = Rgba.black;
  int secondaryColor = Rgba.white;
  final Map<String, Object?> settings = {};
  late final History history = History(this);
  final List<void Function(DocumentChange)> _listeners = [];
  int _idCounter = 0;
  bool dirty = false;

  Document({
    required int width,
    required int height,
    this.name = 'Untitled',
    List<int>? palette,
    bool addDefaultContent = true,
  })  : _width = width, // ignore: prefer_initializing_formals
        _height = height, // ignore: prefer_initializing_formals
        palette = palette ?? List.of(defaultPalette) {
    if (addDefaultContent) {
      frames.add(Frame(id: newId('f')));
      layers.add(Layer(id: newId('l'), name: 'Layer 1'));
    }
  }

  int get width => _width;
  int get height => _height;
  IRect get bounds => IRect(0, 0, _width, _height);

  String newId(String prefix) {
    String id;
    do {
      id = '$prefix${++_idCounter}';
    } while (layers.any((l) => l.id == id) || frames.any((f) => f.id == id));
    return id;
  }

  // ---- listeners ----
  void addListener(void Function(DocumentChange) l) => _listeners.add(l);
  void removeListener(void Function(DocumentChange) l) => _listeners.remove(l);
  void notify(DocumentChange change) {
    if (change is! ActiveChanged && change is! HistoryChanged) dirty = true;
    for (final l in List.of(_listeners)) {
      l(change);
    }
  }

  // ---- active ----
  Layer? get activeLayer =>
      layers.isEmpty ? null : layers[activeLayerIndex.clamp(0, layers.length - 1)];
  Frame get activeFrame => frames[activeFrameIndex.clamp(0, frames.length - 1)];

  void setActiveLayer(int index) {
    if (layers.isEmpty) return;
    activeLayerIndex = index.clamp(0, layers.length - 1);
    notify(const ActiveChanged());
  }

  void setActiveFrame(int index) {
    activeFrameIndex = index.clamp(0, frames.length - 1);
    notify(const ActiveChanged());
  }

  Layer? layerById(String id) {
    for (final l in layers) {
      if (l.id == id) return l;
    }
    return null;
  }

  int frameIndexOf(String id) => frames.indexWhere((f) => f.id == id);

  // ---- cels ----
  static String _key(String layerId, String frameId) => '$layerId:$frameId';

  Cel? celOrNull(String layerId, String frameId) => _cels[_key(layerId, frameId)];

  /// Returns the cel, creating an empty one if needed.
  Cel cel(String layerId, String frameId) => celForKey(_key(layerId, frameId), create: true)!;

  static String celKey(String layerId, String frameId) => _key(layerId, frameId);

  Cel? celForKey(String key, {bool create = false}) {
    var c = _cels[key];
    if (c == null && create) {
      c = _cels[key] = Cel(_width, _height);
      history.attachCel(key, c);
    }
    return c;
  }

  /// Records the current vector paths of a cel for undo before editing them.
  void beginVectorEdit(String layerId, String frameId) {
    history.recordVectors(_key(layerId, frameId), cel(layerId, frameId));
  }

  Cel? get activeCel {
    final l = activeLayer;
    return l == null ? null : cel(l.id, activeFrame.id);
  }

  void setCel(String layerId, String frameId, Cel? cel) {
    if (cel == null) {
      _cels.remove(_key(layerId, frameId));
    } else {
      _cels[_key(layerId, frameId)] = cel;
    }
  }

  Iterable<MapEntry<String, Cel>> get celEntries => _cels.entries;

  // ---- selection ----
  Mask? get selection => _selection;
  bool get hasSelection => _selection != null;

  void setSelection(Mask? mask) {
    final m = (mask == null || mask.isEmpty) ? null : mask;
    history.transaction('Selection', () {
      history.recordSelection(_selection);
      _selection = m;
    });
    notify(const SelectionChanged());
  }

  void restoreSelection(Mask? m) {
    _selection = m;
    notify(const SelectionChanged());
  }

  // ---- structure (recorded in history) ----
  T _structural<T>(String name, T Function() body) => history.transaction(name, () {
        history.recordStructure();
        final r = body();
        notify(const StructureChanged());
        return r;
      });

  Layer addLayer({String? name, LayerType type = LayerType.pixel, int? index}) =>
      _structural('Add layer', () {
        final layer =
            Layer(id: newId('l'), name: name ?? 'Layer ${layers.length + 1}', type: type);
        final i = (index ?? activeLayerIndex + 1).clamp(0, layers.length);
        layers.insert(i, layer);
        activeLayerIndex = i;
        return layer;
      });

  void removeLayer(int index) {
    if (layers.length <= 1 || index < 0 || index >= layers.length) return;
    _structural('Delete layer', () {
      final l = layers.removeAt(index);
      _cels.removeWhere((k, _) => k.startsWith('${l.id}:'));
      activeLayerIndex = activeLayerIndex.clamp(0, layers.length - 1);
    });
  }

  void moveLayer(int from, int to) {
    if (from == to || from < 0 || from >= layers.length) return;
    _structural('Move layer', () {
      final l = layers.removeAt(from);
      final t = to.clamp(0, layers.length);
      layers.insert(t, l);
      activeLayerIndex = t;
    });
  }

  Layer duplicateLayer(int index) => _structural('Duplicate layer', () {
        final src = layers[index];
        final copy = src.copyWith(id: newId('l'), name: '${src.name} copy');
        layers.insert(index + 1, copy);
        for (final f in frames) {
          final c = celOrNull(src.id, f.id);
          if (c != null) setCel(copy.id, f.id, c.clone());
        }
        activeLayerIndex = index + 1;
        return copy;
      });

  void updateLayer(int index, void Function(Layer l) update) =>
      _structural('Layer properties', () => update(layers[index]));

  /// Merges the layer at [index] down into the layer below (lower index).
  void mergeDown(int index,
      {void Function(VectorPath, TiledImage)? vectorRasterizer,
      PixelBuffer? Function(TextSpec)? textRasterizer}) {
    if (index <= 0 || index >= layers.length) return;
    _structural('Merge down', () {
      final top = layers[index], below = layers[index - 1];
      for (final f in frames) {
        final src = celOrNull(top.id, f.id);
        if (src == null || !top.visible) continue;
        final dst = cel(below.id, f.id);
        final buf = dst.image.toBuffer();
        _drawBlended(buf, src.image.toBuffer(), top.opacity, top.blendMode);
        if (src.paths.isNotEmpty && vectorRasterizer != null) {
          _drawBlended(buf, src.vectorRaster(vectorRasterizer).toBuffer(), top.opacity, top.blendMode);
        }
        final t = src.text;
        if (t != null) {
          final r = textRasterizer?.call(t) ?? BitmapFont.renderSpec(t);
          if (r != null) _compositeBuffer(buf, r, t.x.round(), t.y.round(), top.opacity, top.blendMode);
        }
        dst.image.writeBuffer(buf);
      }
      layers.removeAt(index);
      _cels.removeWhere((k, _) => k.startsWith('${top.id}:'));
      activeLayerIndex = index - 1;
    });
  }

  Frame addFrame({int? index, bool duplicate = false}) => _structural('Add frame', () {
        final i = (index ?? activeFrameIndex + 1).clamp(0, frames.length);
        final src = activeFrame;
        final frame = Frame(id: newId('f'), duration: src.duration);
        frames.insert(i, frame);
        if (duplicate) {
          for (final l in layers) {
            final c = celOrNull(l.id, src.id);
            if (c != null) setCel(l.id, frame.id, c.clone());
          }
        }
        activeFrameIndex = i;
        return frame;
      });

  void removeFrame(int index) {
    if (frames.length <= 1 || index < 0 || index >= frames.length) return;
    _structural('Delete frame', () {
      final f = frames.removeAt(index);
      _cels.removeWhere((k, _) => k.endsWith(':${f.id}'));
      activeFrameIndex = activeFrameIndex.clamp(0, frames.length - 1);
    });
  }

  void moveFrame(int from, int to) {
    if (from == to || from < 0 || from >= frames.length) return;
    _structural('Move frame', () {
      final f = frames.removeAt(from);
      final t = to.clamp(0, frames.length);
      frames.insert(t, f);
      activeFrameIndex = t;
    });
  }

  void setFrameDuration(int index, int ms) =>
      _structural('Frame duration', () => frames[index].duration = ms.clamp(1, 60000));

  void resizeCanvas(int width, int height, {int offsetX = 0, int offsetY = 0}) =>
      _structural('Resize canvas', () {
        _width = width;
        _height = height;
        for (final c in _cels.values) {
          c.image.resize(width, height, offsetX: offsetX, offsetY: offsetY);
          for (final p in c.paths) {
            for (final n in p.nodes) {
              n
                ..x += offsetX
                ..y += offsetY
                ..inX += offsetX
                ..inY += offsetY
                ..outX += offsetX
                ..outY += offsetY;
            }
          }
          c.text
            ?..x += offsetX
            ..y += offsetY;
          c.markVectorsChanged();
        }
        _selection = null;
      });

  // ---- snapshots for undo of structural edits ----
  DocumentSnapshot snapshot() => DocumentSnapshot(
        width: _width,
        height: _height,
        layers: [for (final l in layers) l.copyWith()],
        frames: [for (final f in frames) Frame(id: f.id, duration: f.duration)],
        cels: {for (final e in _cels.entries) e.key: e.value.clone()},
        activeLayerIndex: activeLayerIndex,
        activeFrameIndex: activeFrameIndex,
      );

  void restore(DocumentSnapshot s) {
    _width = s.width;
    _height = s.height;
    layers
      ..clear()
      ..addAll([for (final l in s.layers) l.copyWith()]);
    frames
      ..clear()
      ..addAll([for (final f in s.frames) Frame(id: f.id, duration: f.duration)]);
    _cels
      ..clear()
      ..addAll({for (final e in s.cels.entries) e.key: e.value.clone()});
    activeLayerIndex = s.activeLayerIndex.clamp(0, layers.length - 1);
    activeFrameIndex = s.activeFrameIndex.clamp(0, frames.length - 1);
    if (_selection != null && (_selection!.width != _width || _selection!.height != _height)) {
      _selection = null;
    }
    notify(const StructureChanged());
  }

  // ---- convenience ----
  /// Composites all visible layers of [frameIndex] (or the active frame).
  ///
  /// Text cels render through [textRasterizer]; when it is null or returns
  /// null the cel falls back to [BitmapFont.renderSpec] so headless callers
  /// still get a depiction.
  PixelBuffer composite({int? frameIndex, Set<String>? onlyLayers, bool includeHidden = false,
      void Function(VectorPath, TiledImage)? vectorRasterizer,
      PixelBuffer? Function(TextSpec)? textRasterizer}) {
    final frame = frames[(frameIndex ?? activeFrameIndex).clamp(0, frames.length - 1)];
    final out = PixelBuffer(_width, _height);
    for (final l in layers) {
      if (!includeHidden && !l.visible) continue;
      if (onlyLayers != null && !onlyLayers.contains(l.id)) continue;
      final c = celOrNull(l.id, frame.id);
      if (c == null) continue;
      _compositeImage(out, c.image, l.opacity, l.blendMode);
      if (c.paths.isNotEmpty && vectorRasterizer != null) {
        _compositeImage(out, c.vectorRaster(vectorRasterizer), l.opacity, l.blendMode);
      }
      final t = c.text;
      if (t != null && t.runs.isNotEmpty) {
        final buf = textRasterizer?.call(t) ?? BitmapFont.renderSpec(t);
        if (buf != null && buf.width > 0 && buf.height > 0) {
          _compositeBuffer(out, buf, t.x.round(), t.y.round(), l.opacity, l.blendMode);
        }
      }
    }
    return out;
  }

  static void _compositeImage(PixelBuffer out, TiledImage img, int opacity, [String mode = 'normal']) {
    final blend = BlendModes.mode(mode) ?? Rgba.blend;
    final w = out.width;
    for (final index in img.tileIndices) {
      final t = img.tile(index)!;
      final tx = (index % img.columns) * tileSize, ty = (index ~/ img.columns) * tileSize;
      for (var y = 0; y < tileSize; y++) {
        final py = ty + y;
        if (py >= out.height) break;
        for (var x = 0; x < tileSize; x++) {
          final px = tx + x;
          if (px >= w) break;
          final c = t[y * tileSize + x];
          if (c >>> 24 == 0) continue;
          final i = py * w + px;
          out.data[i] = BlendModes.apply(blend, out.data[i], c, opacity);
        }
      }
    }
  }

  /// Blends a free-standing buffer into [out] at offset ([dx], [dy]).
  static void _compositeBuffer(
      PixelBuffer out, PixelBuffer src, int dx, int dy, int opacity, String mode) {
    final blend = BlendModes.mode(mode) ?? Rgba.blend;
    for (var y = 0; y < src.height; y++) {
      final py = dy + y;
      if (py < 0 || py >= out.height) continue;
      for (var x = 0; x < src.width; x++) {
        final px = dx + x;
        if (px < 0 || px >= out.width) continue;
        final c = src.data[y * src.width + x];
        if (c >>> 24 == 0) continue;
        final i = py * out.width + px;
        out.data[i] = BlendModes.apply(blend, out.data[i], c, opacity);
      }
    }
  }

  static void _drawBlended(PixelBuffer dst, PixelBuffer src, int opacity, String mode) {
    if (mode == 'normal' || !BlendModes.isKnown(mode)) {
      dst.drawOver(src, 0, 0, opacity);
      return;
    }
    final f = BlendModes.mode(mode)!;
    for (var i = 0; i < src.data.length && i < dst.data.length; i++) {
      final c = src.data[i];
      if (c >>> 24 == 0) continue;
      dst.data[i] = BlendModes.apply(f, dst.data[i], c, opacity);
    }
  }

  static const List<int> defaultPalette = [
    0xFF000000, 0xFF1D2B53, 0xFF7E2553, 0xFF008751,
    0xFFAB5236, 0xFF5F574F, 0xFFC2C3C7, 0xFFFFF1E8,
    0xFFFF004D, 0xFFFFA300, 0xFFFFEC27, 0xFF00E436,
    0xFF29ADFF, 0xFF83769C, 0xFFFF77A8, 0xFFFFCCAA,
  ];
}

class DocumentSnapshot {
  final int width, height;
  final List<Layer> layers;
  final List<Frame> frames;
  final Map<String, Cel> cels;
  final int activeLayerIndex, activeFrameIndex;
  DocumentSnapshot({
    required this.width,
    required this.height,
    required this.layers,
    required this.frames,
    required this.cels,
    required this.activeLayerIndex,
    required this.activeFrameIndex,
  });
}
