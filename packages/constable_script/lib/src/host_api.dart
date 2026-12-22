import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:constable_core/constable_core.dart';

import 'host_context.dart';
import 'lua_runtime.dart';
import 'manifest.dart';
import 'overlay.dart';
import 'plugin_manager.dart';
import 'script_value.dart';

/// A reference to a cel that stays valid across undo/redo (which can replace
/// [Cel] objects).
class CelRef {
  final Document doc;
  final String layerId;
  final String frameId;
  CelRef(this.doc, this.layerId, this.frameId);
  Cel get cel => doc.cel(layerId, frameId);
  Layer get layer => doc.layerById(layerId) ?? (throw ScriptError('layer no longer exists'));
  String get key => Document.celKey(layerId, frameId);
}

class ByteReader {
  final Uint8List data;
  final ByteData view;
  int pos = 0;
  Endian endian = Endian.little;
  ByteReader(this.data) : view = ByteData.sublistView(data);

  void need(int n) {
    if (pos + n > data.length) throw ScriptError('read past end of data (pos $pos, need $n)');
  }
}

class ByteWriter {
  final BytesBuilder builder = BytesBuilder();
  Endian endian = Endian.little;
  void add(int size, void Function(ByteData b) f) {
    final b = ByteData(size);
    f(b);
    builder.add(b.buffer.asUint8List());
  }
}

/// Builds the `constable` module for one plugin instance.
class HostApi {
  final PluginManager manager;
  final PluginInstance inst;
  HostApi(this.manager, this.inst);

  HostContext get host => manager.host;
  LuaRuntime get rt => inst.runtime;
  PluginManifest get manifest => inst.manifest;

  void install() {
    rt.registerType('Document', _documentMethods());
    rt.registerType('Cel', _celMethods());
    rt.registerType('Mask', _maskMethods());
    rt.registerType('Image', _imageMethods());
    rt.registerType('Reader', _readerMethods());
    rt.registerType('Writer', _writerMethods());
    final module = <String, Object?>{
      'apiVersion': hostApiVersion.toString(),
      'plugin': {'id': manifest.id, 'name': manifest.name, 'version': manifest.version},
      'log': (List<Object?> a) {
        manager.log(inst.id, 'info', a.map((e) => '$e').join(' '));
        return null;
      },
      'app': _app(),
      'documents': _documents(),
      'color': _color(),
      'raster': _raster(),
      'history': _history(),
      'tools': _tools(),
      'commands': _commands(),
      'formats': _formats(),
      'overlay': _overlay(),
      'snap': _snap(),
      'ui': _ui(),
      'settings': _settings(),
      'events': _events(),
      'timer': _timer(),
      'clipboard': _clipboard(),
      'image': _imageModule(),
      'mask': _maskModule(),
      'blend': _blend(),
      'text': {
        'render': (List<Object?> a) {
          final o = a.table(1, 'options', optional: true);
          return imageObj(BitmapFont.render(a.str(0, 'text'),
              scale: o.intOr('scale', 1).clamp(1, 64),
              color: o.intOr('color', 0xFFFFFFFF),
              spacing: o.intOr('spacing', 1),
              lineSpacing: o.intOr('lineSpacing', 2)));
        },
        'outline': (List<Object?> a) {
          final o = a.table(1, 'options', optional: true);
          return [
            for (final p in BitmapFont.outlines(a.str(0, 'text'),
                x: o.numOr('x', 0).toDouble(),
                y: o.numOr('y', 0).toDouble(),
                scale: o.intOr('scale', 1).clamp(1, 64),
                color: o.intOr('color', 0xFF000000),
                spacing: o.intOr('spacing', 1),
                lineSpacing: o.intOr('lineSpacing', 2)))
              {
                'id': p.id,
                'closed': p.closed,
                'fill': p.fillColor,
                'nodes': [for (final n in p.nodes) {'x': n.x, 'y': n.y}],
              },
          ];
        },
        'rasterize': (List<Object?> a) {
          final runs = _runs(a.arg(0));
          final cb = retain(a.fn(1, 'callback'));
          host.rasterizeText(runs, (buf) {
            manager.runGuarded(
                inst, 'rasterize', () => cb.call([buf == null ? null : imageObj(buf)]));
            cb.release();
            manager.commitOpenTransactions();
            host.requestRepaint();
          });
          return null;
        },
      },
      'io': _io(),
      'codec': _codec(),
      'json': _json(),
    };
    rt.setGlobal('constable', module);
    rt.registerModule('constable', rt.getGlobal('constable'));
  }

  // ---------------------------------------------------------------- helpers
  Document _activeDoc() => host.activeDocument ?? (throw ScriptError('no active document'));

  static HostObject docObj(Document d) => HostObject('Document', d);
  static HostObject maskObj(Mask m) => HostObject('Mask', m);
  static HostObject imageObj(PixelBuffer b) => HostObject('Image', b);

  Document _maskDoc(List<Object?> a, int i) {
    final v = a.arg(i);
    if (v is HostObject && v.value is Document) return v.value as Document;
    return _activeDoc();
  }

  /// Runs a mutation inside a transaction (opening one if needed).
  T _edit<T>(Document d, T Function() f, [String? label]) {
    final r = d.history.inTransaction
        ? f()
        : d.history.transaction(label ?? manifest.name, f);
    d.notify(const PixelsChanged());
    return r;
  }

  void _checkEditable(CelRef c) {
    if (c.layer.locked) throw ScriptError('layer "${c.layer.name}" is locked');
  }

  static int _toInt(Object? v) => v is num ? v.floor() : 0;

  /// Normalizes Lua run tables into plain maps for [TextRun] consumers.
  static List<TextRun> _runs(Object? v) => [
        for (final r in (v as List? ?? const []))
          if (r is Map)
            {
              'text': (r['text'] ?? '').toString(),
              if (r['font'] != null) 'font': r['font'].toString(),
              'size': r['size'] is num ? (r['size'] as num).toDouble() : 8.0,
              'bold': r['bold'] == true,
              'italic': r['italic'] == true,
              if (r['color'] is num) 'color': (r['color'] as num).toInt(),
            }
      ];

  static List<IPoint> _ipts(List<Object?> flat) => [
        for (var i = 0; i + 1 < flat.length; i += 2) (x: _toInt(flat[i]), y: _toInt(flat[i + 1]))
      ];

  static List<Object?> _flat(List<IPoint> pts) => [for (final p in pts) ...[p.x, p.y]];

  static List<Point2> _fpts(List<Object?> flat) => [
        for (var i = 0; i + 1 < flat.length; i += 2)
          Point2((flat[i] as num? ?? 0).toDouble(), (flat[i + 1] as num? ?? 0).toDouble())
      ];

  Mask _sameSize(Mask m, Document d) {
    if (m.width != d.width || m.height != d.height) {
      throw ScriptError('mask size ${m.width}x${m.height} does not match document ${d.width}x${d.height}');
    }
    return m;
  }

  Map<String, Object?> _layerInfo(Document d, int i) {
    final l = d.layers[i];
    return {
      'index': i + 1,
      'id': l.id,
      'name': l.name,
      'type': l.type.name,
      'visible': l.visible,
      'locked': l.locked,
      'opacity': l.opacity,
      'blendMode': l.blendMode,
      'meta': Map<String, Object?>.of(l.meta),
      'active': i == d.activeLayerIndex,
    };
  }

  int _layerIndex(Document d, Object? v, [bool allowNull = true]) {
    if (v == null && allowNull) return d.activeLayerIndex;
    final i = _toInt(v) - 1;
    if (i < 0 || i >= d.layers.length) throw ScriptError('layer index $v out of range');
    return i;
  }

  int _frameIndex(Document d, Object? v, [bool allowNull = true]) {
    if (v == null && allowNull) return d.activeFrameIndex;
    final i = _toInt(v) - 1;
    if (i < 0 || i >= d.frames.length) throw ScriptError('frame index $v out of range');
    return i;
  }

  // -------------------------------------------------------------- app
  Map<String, Object?> _app() => {
        'activeDocument': (List<Object?> a) {
          final d = host.activeDocument;
          return d == null ? null : docObj(d);
        },
        'documents': (List<Object?> a) => [for (final d in host.documents) docObj(d)],
        'open': (List<Object?> a) {
          host.openDocument(a.obj<Document>(0, 'Document'));
          return null;
        },
        'activate': (List<Object?> a) {
          host.activateDocument(a.obj<Document>(0, 'Document'));
          return null;
        },
        'primaryColor': (List<Object?> a) => host.activeDocument?.primaryColor ?? Rgba.black,
        'secondaryColor': (List<Object?> a) => host.activeDocument?.secondaryColor ?? Rgba.white,
        'setPrimaryColor': (List<Object?> a) {
          final d = _activeDoc();
          d.primaryColor = a.int_(0, 'color');
          d.notify(const ActiveChanged());
          manager.changed();
          return null;
        },
        'setSecondaryColor': (List<Object?> a) {
          final d = _activeDoc();
          d.secondaryColor = a.int_(0, 'color');
          d.notify(const ActiveChanged());
          manager.changed();
          return null;
        },
        'swapColors': (List<Object?> a) {
          final d = _activeDoc();
          final p = d.primaryColor;
          d.primaryColor = d.secondaryColor;
          d.secondaryColor = p;
          d.notify(const ActiveChanged());
          manager.changed();
          return null;
        },
        'zoom': (List<Object?> a) => host.zoom,
        'notify': (List<Object?> a) {
          host.notify(a.str(0, 'message'), level: a.str(1, 'level', 'info'));
          return null;
        },
        'repaint': (List<Object?> a) {
          host.requestRepaint();
          return null;
        },
        'activeTool': (List<Object?> a) => manager.activeToolId,
      };

  // ------------------------------------------------------- documents
  Map<String, Object?> _documents() => {
        'create': (List<Object?> a) {
          final o = a.table(0, 'options', optional: true);
          final w = o.intOr('width', 32), h = o.intOr('height', 32);
          if (w < 1 || h < 1 || w > 16384 || h > 16384) throw ScriptError('invalid size ${w}x$h');
          final pal = o['palette'];
          final d = Document(
            width: w,
            height: h,
            name: o.strOr('name', 'Untitled')!,
            palette: pal is List ? pal.whereType<int>().toList() : null,
          );
          return docObj(d);
        },
      };

  MethodTable _documentMethods() {
    Document self(List<Object?> a) => a.obj<Document>(0, 'Document');
    return {
      'width': (a) => self(a).width,
      'height': (a) => self(a).height,
      'name': (a) => self(a).name,
      'setName': (a) {
        self(a).name = a.str(1, 'name');
        manager.changed();
        return null;
      },
      'isActive': (a) => identical(self(a), host.activeDocument),
      // layers
      'layerCount': (a) => self(a).layers.length,
      'layer': (a) {
        final d = self(a);
        return _layerInfo(d, _layerIndex(d, a.arg(1)));
      },
      'layers': (a) {
        final d = self(a);
        return [for (var i = 0; i < d.layers.length; i++) _layerInfo(d, i)];
      },
      'activeLayerIndex': (a) => self(a).activeLayerIndex + 1,
      'setActiveLayer': (a) {
        final d = self(a);
        d.setActiveLayer(_layerIndex(d, a.arg(1), false));
        return null;
      },
      'addLayer': (a) {
        final d = self(a);
        final o = a.table(1, 'options', optional: true);
        final idx = o['index'] is num ? _toInt(o['index']) - 1 : null;
        final type = switch (o['type']) {
          'vector' => LayerType.vector,
          'text' => LayerType.text,
          _ => LayerType.pixel,
        };
        d.addLayer(name: o.strOr('name'), type: type, index: idx);
        return d.activeLayerIndex + 1;
      },
      'removeLayer': (a) {
        final d = self(a);
        d.removeLayer(_layerIndex(d, a.arg(1)));
        return null;
      },
      'moveLayer': (a) {
        final d = self(a);
        d.moveLayer(_layerIndex(d, a.arg(1), false), a.int_(2, 'to') - 1);
        return null;
      },
      'duplicateLayer': (a) {
        final d = self(a);
        d.duplicateLayer(_layerIndex(d, a.arg(1)));
        return d.activeLayerIndex + 1;
      },
      'mergeDown': (a) {
        final d = self(a);
        d.mergeDown(_layerIndex(d, a.arg(1)), vectorRasterizer: Kernels.rasterizePath);
        return null;
      },
      'updateLayer': (a) {
        final d = self(a);
        final i = _layerIndex(d, a.arg(1));
        final o = a.table(2, 'properties');
        d.updateLayer(i, (l) {
          if (o['name'] is String) l.name = o['name'] as String;
          if (o['visible'] is bool) l.visible = o['visible'] as bool;
          if (o['locked'] is bool) l.locked = o['locked'] as bool;
          if (o['opacity'] is num) l.opacity = _toInt(o['opacity']).clamp(0, 255);
          if (o['blendMode'] is String) {
            final m = o['blendMode'] as String;
            if (!BlendModes.isKnown(m)) throw ScriptError('unknown blend mode "$m"');
            l.blendMode = m;
          }
          if (o['type'] == 'pixel' || o['type'] == 'vector') {
            l.type = o['type'] == 'vector' ? LayerType.vector : LayerType.pixel;
          }
          if (o['meta'] is Map) {
            for (final e in (o['meta'] as Map).entries) {
              final v = e.value;
              if (v == null) {
                l.meta.remove(e.key.toString());
              } else {
                l.meta[e.key.toString()] = v;
              }
            }
          }
        });
        return null;
      },
      // frames
      'frameCount': (a) => self(a).frames.length,
      'frame': (a) {
        final d = self(a);
        final i = _frameIndex(d, a.arg(1));
        return {'index': i + 1, 'id': d.frames[i].id, 'duration': d.frames[i].duration};
      },
      'activeFrameIndex': (a) => self(a).activeFrameIndex + 1,
      'setActiveFrame': (a) {
        final d = self(a);
        d.setActiveFrame(_frameIndex(d, a.arg(1), false));
        manager.changed();
        return null;
      },
      'addFrame': (a) {
        final d = self(a);
        final o = a.table(1, 'options', optional: true);
        d.addFrame(
            index: o['index'] is num ? _toInt(o['index']) - 1 : null,
            duplicate: o.boolOr('duplicate', false));
        return d.activeFrameIndex + 1;
      },
      'removeFrame': (a) {
        final d = self(a);
        d.removeFrame(_frameIndex(d, a.arg(1)));
        return null;
      },
      'moveFrame': (a) {
        final d = self(a);
        d.moveFrame(_frameIndex(d, a.arg(1), false), a.int_(2, 'to') - 1);
        return null;
      },
      'setFrameDuration': (a) {
        final d = self(a);
        d.setFrameDuration(_frameIndex(d, a.arg(1), false), a.int_(2, 'ms'));
        return null;
      },
      // cels and pixels
      'cel': (a) {
        final d = self(a);
        final li = _layerIndex(d, a.arg(1)), fi = _frameIndex(d, a.arg(2));
        return HostObject('Cel', CelRef(d, d.layers[li].id, d.frames[fi].id));
      },
      'composite': (a) {
        final d = self(a);
        final o = a.table(1, 'options', optional: true);
        final fi = o['frame'] == null ? null : _frameIndex(d, o['frame']);
        Set<String>? only;
        if (o['layers'] is List) {
          only = {for (final i in o['layers'] as List) d.layers[_layerIndex(d, i, false)].id};
        }
        return imageObj(d.composite(
            frameIndex: fi,
            onlyLayers: only,
            includeHidden: o.boolOr('includeHidden', false),
            vectorRasterizer: Kernels.rasterizePath));
      },
      // selection
      'selection': (a) {
        final s = self(a).selection;
        return s == null ? null : maskObj(s.clone());
      },
      'hasSelection': (a) => self(a).hasSelection,
      'setSelection': (a) {
        final d = self(a);
        final v = a.arg(1);
        if (v == null) {
          _edit(d, () => d.setSelection(null), 'Deselect');
          return null;
        }
        final m = _sameSize(a.obj<Mask>(1, 'Mask'), d);
        final op = maskOpFromName(a.arg(2) as String?);
        final base = d.selection ?? Mask(d.width, d.height);
        _edit(d, () => d.setSelection(op == MaskOp.replace ? m.clone() : base.combine(m, op)), 'Select');
        return null;
      },
      'selectAll': (a) {
        final d = self(a);
        _edit(d, () => d.setSelection(Mask.full(d.width, d.height)), 'Select all');
        return null;
      },
      'deselect': (a) {
        final d = self(a);
        _edit(d, () => d.setSelection(null), 'Deselect');
        return null;
      },
      'mask': (a) => maskObj(Mask(self(a).width, self(a).height)),
      // misc
      'palette': (a) => List<int>.of(self(a).palette),
      'setPalette': (a) {
        final d = self(a);
        d.palette = a.list(1, 'colors').whereType<int>().toList();
        d.notify(const ActiveChanged());
        manager.changed();
        return null;
      },
      'resize': (a) {
        final d = self(a);
        final o = a.table(3, 'options', optional: true);
        final w = a.int_(1, 'width'), h = a.int_(2, 'height');
        if (w < 1 || h < 1 || w > 16384 || h > 16384) throw ScriptError('invalid size ${w}x$h');
        d.resizeCanvas(w, h, offsetX: o.intOr('offsetX', 0), offsetY: o.intOr('offsetY', 0));
        return null;
      },
      'setting': (a) {
        final v = self(a).settings[a.str(1, 'key')];
        return v ?? a.arg(2);
      },
      'setSetting': (a) {
        final d = self(a);
        d.settings[a.str(1, 'key')] = a.arg(2);
        d.notify(const ActiveChanged());
        return null;
      },
      'undo': (a) {
        self(a).history.undo();
        return null;
      },
      'redo': (a) {
        self(a).history.redo();
        return null;
      },
    };
  }

  // ------------------------------------------------------------- cels
  MethodTable _celMethods() {
    CelRef self(List<Object?> a) => a.obj<CelRef>(0, 'Cel');
    Map<String, Object?> pathToScript(VectorPath p) => {
          'id': p.id,
          'closed': p.closed,
          'stroke': p.strokeColor,
          'fill': p.fillColor,
          'width': p.strokeWidth,
          'nodes': [
            for (final n in p.nodes)
              {'x': n.x, 'y': n.y, 'inX': n.inX, 'inY': n.inY, 'outX': n.outX, 'outY': n.outY}
          ],
        };
    VectorPath pathFromScript(Map<Object?, Object?> t, String id) {
      final nodes = <PathNode>[];
      for (final n in (t['nodes'] as List? ?? const [])) {
        if (n is! Map) continue;
        final m = n.cast<Object?, Object?>();
        final x = m.numOr('x', 0), y = m.numOr('y', 0);
        nodes.add(PathNode(x, y,
            inX: m.numOr('inX', x), inY: m.numOr('inY', y), outX: m.numOr('outX', x), outY: m.numOr('outY', y)));
      }
      return VectorPath(
        id: id,
        nodes: nodes,
        closed: t.boolOr('closed', false),
        strokeColor: t['stroke'] is int ? t['stroke'] as int : null,
        fillColor: t['fill'] is int ? t['fill'] as int : null,
        strokeWidth: t.intOr('width', 1).clamp(0, 64),
      );
    }

    void editPaths(CelRef c, void Function(Cel cel) f) {
      _checkEditable(c);
      _edit(c.doc, () {
        c.doc.beginVectorEdit(c.layerId, c.frameId);
        f(c.cel);
        c.cel.markVectorsChanged();
      }, 'Edit path');
    }

    String newPathId(Cel cel) {
      var i = cel.paths.length + 1;
      while (cel.paths.any((p) => p.id == 'p$i')) {
        i++;
      }
      return 'p$i';
    }

    Mask? clipFor(CelRef c, Map<Object?, Object?> o) =>
        o.boolOr('clip', true) ? c.doc.selection : null;

    return {
      'layer': (a) {
        final c = self(a);
        return _layerInfo(c.doc, c.doc.layers.indexOf(c.layer));
      },
      'frameIndex': (a) => self(a).doc.frameIndexOf(self(a).frameId) + 1,
      'width': (a) => self(a).doc.width,
      'height': (a) => self(a).doc.height,
      'get': (a) => self(a).cel.image.get(a.int_(1, 'x'), a.int_(2, 'y')),
      'set': (a) {
        final c = self(a);
        _checkEditable(c);
        _edit(c.doc, () => c.cel.image.set(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'color')));
        return null;
      },
      'blend': (a) {
        final c = self(a);
        _checkEditable(c);
        final x = a.int_(1, 'x'), y = a.int_(2, 'y');
        _edit(c.doc, () => c.cel.image.set(x, y, Rgba.blend(c.cel.image.get(x, y), a.int_(3, 'color'))));
        return null;
      },
      'fill': (a) {
        final c = self(a);
        _checkEditable(c);
        final m = _sameSize(a.obj<Mask>(1, 'Mask'), c.doc);
        final color = a.int_(2, 'color');
        final o = a.table(3, 'options', optional: true);
        _edit(c.doc, () => Kernels.paintMask(c.cel.image, m, color,
            clip: clipFor(c, o), replace: o.boolOr('replace', false)));
        return null;
      },
      'clear': (a) {
        final c = self(a);
        _checkEditable(c);
        final v = a.arg(1);
        _edit(c.doc, () {
          if (v == null) {
            final sel = c.doc.selection;
            sel == null ? c.cel.image.clear() : Kernels.paintMask(c.cel.image, sel, 0, replace: true);
          } else {
            Kernels.paintMask(c.cel.image, _sameSize(a.obj<Mask>(1, 'Mask'), c.doc), 0, replace: true);
          }
        }, 'Clear');
        return null;
      },
      'image': (a) => imageObj(self(a).cel.image.toBuffer()),
      'region': (a) => imageObj(self(a).cel.image.toBuffer(
          IRect.ltwh(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'w'), a.int_(4, 'h')))),
      'put': (a) {
        final c = self(a);
        _checkEditable(c);
        final img = a.obj<PixelBuffer>(1, 'Image');
        final dx = a.int_(2, 'x', 0), dy = a.int_(3, 'y', 0);
        final o = a.table(4, 'options', optional: true);
        final blend = o.boolOr('blend', false);
        final maskV = o['mask'];
        final mask = maskV is HostObject && maskV.value is Mask ? maskV.value as Mask : null;
        final clip = o.boolOr('clip', false) ? c.doc.selection : null;
        _edit(c.doc, () {
          final t = c.cel.image;
          for (var y = 0; y < img.height; y++) {
            for (var x = 0; x < img.width; x++) {
              final tx = dx + x, ty = dy + y;
              if (!t.inBounds(tx, ty)) continue;
              if (mask != null && !mask.contains(x, y)) continue;
              if (clip != null && !clip.contains(tx, ty)) continue;
              final s = img.data[y * img.width + x];
              t.set(tx, ty, blend ? Rgba.blend(t.get(tx, ty), s) : s);
            }
          }
        });
        return null;
      },
      // text layers
      'text': (a) {
        final t = self(a).cel.text;
        return t == null
            ? null
            : {
                'x': t.x,
                'y': t.y,
                'runs': [for (final r in t.runs) r.toJson()],
              };
      },
      'setText': (a) {
        final c = self(a);
        _checkEditable(c);
        final spec = a.arg(1) == null
            ? null
            : TextSpec.fromJson((_plain(a.arg(1)) as Map).cast<String, Object?>());
        editPaths(c, (cel) => cel.text = spec);
        return null;
      },
      'isEmpty': (a) => self(a).cel.image.isEmpty && self(a).cel.paths.isEmpty && self(a).cel.text == null,
      'bounds': (a) {
        final img = self(a).cel.image;
        final m = Mask(img.width, img.height);
        for (var y = 0; y < img.height; y++) {
          for (var x = 0; x < img.width; x++) {
            if (img.get(x, y) >>> 24 != 0) m.data[y * img.width + x] = 1;
          }
        }
        final b = m.bounds;
        return b.isEmpty ? null : MultiValue([b.left, b.top, b.width, b.height]);
      },
      // vectors
      'paths': (a) => [for (final p in self(a).cel.paths) pathToScript(p)],
      'path': (a) {
        final id = a.str(1, 'id');
        final p = self(a).cel.paths.where((p) => p.id == id).firstOrNull;
        return p == null ? null : pathToScript(p);
      },
      'addPath': (a) {
        final c = self(a);
        final t = a.table(1, 'path');
        late String id;
        editPaths(c, (cel) {
          id = t['id'] is String && !cel.paths.any((p) => p.id == t['id']) ? t['id'] as String : newPathId(cel);
          cel.paths.add(pathFromScript(t, id));
        });
        return id;
      },
      'updatePath': (a) {
        final c = self(a);
        final id = a.str(1, 'id');
        final t = a.table(2, 'path');
        editPaths(c, (cel) {
          final i = cel.paths.indexWhere((p) => p.id == id);
          if (i < 0) throw ScriptError('no path "$id"');
          cel.paths[i] = pathFromScript(t, id);
        });
        return null;
      },
      'removePath': (a) {
        final c = self(a);
        final id = a.str(1, 'id');
        editPaths(c, (cel) => cel.paths.removeWhere((p) => p.id == id));
        return null;
      },
      'setPaths': (a) {
        final c = self(a);
        final list = a.list(1, 'paths');
        editPaths(c, (cel) {
          cel.paths.clear();
          for (final t in list) {
            if (t is! Map) continue;
            final m = t.cast<Object?, Object?>();
            final id = m['id'] is String ? m['id'] as String : newPathId(cel);
            cel.paths.add(pathFromScript(m, id));
          }
        });
        return null;
      },
      'hitTest': (a) {
        final c = self(a);
        final x = a.num_(1, 'x'), y = a.num_(2, 'y'), tol = a.num_(3, 'tolerance', 2);
        for (final p in c.cel.paths.reversed) {
          if (Kernels.distanceToPath(p, x, y) <= tol) return p.id;
        }
        return null;
      },
      'rasterizePaths': (a) {
        final c = self(a);
        _checkEditable(c);
        _edit(c.doc, () {
          c.doc.beginVectorEdit(c.layerId, c.frameId);
          for (final p in c.cel.paths) {
            Kernels.rasterizePath(p, c.cel.image);
          }
          c.cel.paths.clear();
          c.cel.markVectorsChanged();
        }, 'Rasterize paths');
        return null;
      },
    };
  }

  // ------------------------------------------------------------- masks
  MethodTable _maskMethods() {
    Mask self(List<Object?> a) => a.obj<Mask>(0, 'Mask');
    return {
      'width': (a) => self(a).width,
      'height': (a) => self(a).height,
      'get': (a) => self(a).get(a.int_(1, 'x'), a.int_(2, 'y')),
      'contains': (a) => self(a).contains(a.int_(1, 'x'), a.int_(2, 'y')),
      'set': (a) {
        self(a).set(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'value', 255).clamp(0, 255));
        return null;
      },
      'fillRect': (a) {
        self(a).fillRect(IRect.ltwh(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'w'), a.int_(4, 'h')),
            a.int_(5, 'value', 255).clamp(0, 255));
        return null;
      },
      'count': (a) => self(a).count,
      'isEmpty': (a) => self(a).isEmpty,
      'bounds': (a) {
        final b = self(a).bounds;
        return b.isEmpty ? null : MultiValue([b.left, b.top, b.width, b.height]);
      },
      'clone': (a) => maskObj(self(a).clone()),
      'invert': (a) => maskObj(self(a).inverted()),
      'translate': (a) => maskObj(self(a).translated(a.int_(1, 'dx'), a.int_(2, 'dy'))),
      'combine': (a) {
        final m = self(a), o = a.obj<Mask>(1, 'Mask');
        if (o.width != m.width || o.height != m.height) throw ScriptError('mask sizes differ');
        return maskObj(m.combine(o, maskOpFromName(a.str(2, 'op', 'add'))));
      },
    };
  }

  Map<String, Object?> _maskModule() => {
        'new': (List<Object?> a) {
          final d = host.activeDocument;
          final w = a.int_(0, 'width', d?.width ?? 1), h = a.int_(1, 'height', d?.height ?? 1);
          return maskObj(Mask(w, h));
        },
      };

  // ------------------------------------------------------------ images
  MethodTable _imageMethods() {
    PixelBuffer self(List<Object?> a) => a.obj<PixelBuffer>(0, 'Image');
    return {
      'width': (a) => self(a).width,
      'height': (a) => self(a).height,
      'get': (a) => self(a).get(a.int_(1, 'x'), a.int_(2, 'y')),
      'set': (a) {
        self(a).set(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'color'));
        return null;
      },
      'fill': (a) {
        self(a).data.fillRange(0, self(a).data.length, a.int_(1, 'color'));
        return null;
      },
      'clone': (a) => imageObj(self(a).clone()),
      'crop': (a) => imageObj(self(a).crop(IRect.ltwh(a.int_(1, 'x'), a.int_(2, 'y'), a.int_(3, 'w'), a.int_(4, 'h')))),
      'scaled': (a) => imageObj(self(a).scaled(a.int_(1, 'factor').clamp(1, 64))),
      'draw': (a) {
        self(a).drawOver(a.obj<PixelBuffer>(1, 'Image'), a.int_(2, 'x', 0), a.int_(3, 'y', 0),
            (a.num_(4, 'opacity', 1) * 255).round().clamp(0, 255));
        return null;
      },
      'blit': (a) {
        final dst = self(a), src = a.obj<PixelBuffer>(1, 'Image');
        final dx = a.int_(2, 'x', 0), dy = a.int_(3, 'y', 0);
        for (var y = 0; y < src.height; y++) {
          for (var x = 0; x < src.width; x++) {
            dst.set(dx + x, dy + y, src.data[y * src.width + x]);
          }
        }
        return null;
      },
      'flip': (a) {
        final img = self(a);
        final horizontal = a.str(1, 'direction', 'horizontal') != 'vertical';
        final src = img.clone();
        for (var y = 0; y < img.height; y++) {
          for (var x = 0; x < img.width; x++) {
            img.data[y * img.width + x] = horizontal
                ? src.data[y * img.width + (img.width - 1 - x)]
                : src.data[(img.height - 1 - y) * img.width + x];
          }
        }
        return null;
      },
      'mapPixels': (a) {
        final dst = self(a), src = a.obj<PixelBuffer>(1, 'Image');
        final fn = a.fn(2, 'fn');
        for (var i = 0; i < dst.data.length; i++) {
          final c = src.data[i], v = fn.call([c]);
          dst.data[i] = v is num ? v.toInt() : c;
        }
        return null;
      },
      'applyLut': (a) {
        final src = a.obj<PixelBuffer>(1, 'Image');
        List<int> lut(int i) => [
              for (final v in a.list(i, 'lut')) (v as num).toInt() & 0xFF
            ];
        final r = lut(2);
        if (r.length < 256) throw ScriptError('lut needs 256 entries', null);
        self(a).applyLut(
            src, r, a.length > 3 ? lut(3) : null, a.length > 4 ? lut(4) : null);
        return null;
      },
      'convolve': (a) {
        final src = a.obj<PixelBuffer>(1, 'Image');
        final kernel = [
          for (final v in a.list(2, 'kernel')) (v as num).toDouble()
        ];
        final n = a.int_(3, 'n');
        if (n < 1 || kernel.length != n * n) {
          throw ScriptError('kernel needs n*n entries', null);
        }
        self(a).convolve(src, kernel, n,
            divisor: a.num_(4, 'divisor', 0).toDouble(),
            bias: a.num_(5, 'bias', 0).toDouble());
        return null;
      },
      'rgba': (a) => ByteString.fromBytes(self(a).toRgbaBytes()),
      'masked': (a) {
        final img = self(a), m = a.obj<Mask>(1, 'Mask');
        final ox = a.int_(2, 'x', 0), oy = a.int_(3, 'y', 0);
        final out = img.clone();
        for (var y = 0; y < img.height; y++) {
          for (var x = 0; x < img.width; x++) {
            if (!m.contains(x + ox, y + oy)) out.data[y * img.width + x] = 0;
          }
        }
        return imageObj(out);
      },
      'bounds': (a) {
        final img = self(a);
        var b = IRect.empty;
        for (var y = 0; y < img.height; y++) {
          for (var x = 0; x < img.width; x++) {
            if (img.data[y * img.width + x] >>> 24 != 0) b = b.expandToInclude(x, y);
          }
        }
        return b.isEmpty ? null : MultiValue([b.left, b.top, b.width, b.height]);
      },
      'replaceColor': (a) {
        final img = self(a);
        final from = a.int_(1, 'from'), to = a.int_(2, 'to');
        for (var i = 0; i < img.data.length; i++) {
          if (img.data[i] == from) img.data[i] = to;
        }
        return null;
      },
      'colors': (a) {
        final set = <int>{};
        for (final c in self(a).data) {
          if (c >>> 24 != 0) set.add(c);
          if (set.length > 4096) break;
        }
        return set.toList();
      },
    };
  }

  Map<String, Object?> _imageModule() => {
        'new': (List<Object?> a) {
          final w = a.int_(0, 'width'), h = a.int_(1, 'height');
          if (w < 0 || h < 0 || w * h > 1 << 26) throw ScriptError('invalid image size');
          final b = PixelBuffer(w, h);
          final fill = a.arg(2);
          if (fill is int) b.data.fillRange(0, b.data.length, fill);
          return imageObj(b);
        },
        'fromRgba': (List<Object?> a) {
          final w = a.int_(0, 'width'), h = a.int_(1, 'height');
          final bytes = ByteString.toBytes(a.str(2, 'bytes'));
          if (bytes.length < w * h * 4) throw ScriptError('not enough RGBA data');
          return imageObj(PixelBuffer.fromRgbaBytes(w, h, bytes));
        },
      };

  // ------------------------------------------------------------- blend
  Map<String, Object?> _blend() => {
        'modes': (List<Object?> a) => BlendModes.names,
        'register': (List<Object?> a) {
          final name = a.str(0, 'name');
          final fn = retain(a.fn(1, 'fn'));
          inst.blendModes.add(name);
          BlendModes.register(name, (dst, src) {
            try {
              final r = fn.callMulti([dst, src]);
              return r.isNotEmpty && r[0] is int ? r[0] as int : dst;
            } catch (_) {
              return dst;
            }
          });
          return null;
        },
        'unregister': (List<Object?> a) {
          final name = a.str(0, 'name');
          inst.blendModes.remove(name);
          BlendModes.unregister(name);
          return null;
        },
      };

  // ------------------------------------------------------------- color
  Map<String, Object?> _color() => {
        'rgba': (List<Object?> a) => Rgba.fromArgb(
            a.int_(3, 'a', 255), a.int_(0, 'r'), a.int_(1, 'g'), a.int_(2, 'b')),
        'unpack': (List<Object?> a) {
          final c = a.int_(0, 'color');
          return MultiValue([Rgba.r(c), Rgba.g(c), Rgba.b(c), Rgba.a(c)]);
        },
        'hex': (List<Object?> a) => Rgba.toHex(a.int_(0, 'color')),
        'parse': (List<Object?> a) => Rgba.parseHex(a.str(0, 'hex')),
        'blend': (List<Object?> a) => Rgba.blend(a.int_(0, 'dst'), a.int_(1, 'src'),
            (a.num_(2, 'opacity', 1) * 255).round().clamp(0, 255)),
        'distance': (List<Object?> a) => Rgba.distance(a.int_(0, 'a'), a.int_(1, 'b')),
        'withAlpha': (List<Object?> a) => Rgba.withAlpha(a.int_(0, 'color'), a.int_(1, 'alpha')),
      };

  // ------------------------------------------------------------ raster
  Map<String, Object?> _raster() => {
        'line': (List<Object?> a) =>
            _flat(Kernels.line(a.int_(0, 'x0'), a.int_(1, 'y0'), a.int_(2, 'x1'), a.int_(3, 'y1'))),
        'pixelPerfect': (List<Object?> a) => _flat(Kernels.pixelPerfect(_ipts(a.list(0, 'points')))),
        'brush': (List<Object?> a) => _flat(Kernels.brushShape(a.str(0, 'shape', 'square'), a.int_(1, 'size', 1))),
        'stamp': (List<Object?> a) {
          final d = _maskDoc(a, 2);
          return maskObj(Kernels.stampPoints(d.width, d.height, _ipts(a.list(0, 'points')), _ipts(a.list(1, 'offsets'))));
        },
        'points': (List<Object?> a) {
          final d = _maskDoc(a, 1);
          return maskObj(Kernels.pointsMask(d.width, d.height, _ipts(a.list(0, 'points'))));
        },
        'rect': (List<Object?> a) {
          final o = a.table(4, 'options', optional: true);
          final d = _maskDoc([o['document']], 0);
          return maskObj(Kernels.rect(d.width, d.height, a.int_(0, 'x0'), a.int_(1, 'y0'), a.int_(2, 'x1'), a.int_(3, 'y1'),
              filled: o.boolOr('filled', false), thickness: o.intOr('thickness', 1).clamp(1, 256)));
        },
        'ellipse': (List<Object?> a) {
          final o = a.table(4, 'options', optional: true);
          final d = _maskDoc([o['document']], 0);
          return maskObj(Kernels.ellipse(d.width, d.height, a.int_(0, 'x0'), a.int_(1, 'y0'), a.int_(2, 'x1'), a.int_(3, 'y1'),
              filled: o.boolOr('filled', false), thickness: o.intOr('thickness', 1).clamp(1, 256)));
        },
        'polygon': (List<Object?> a) {
          final d = _maskDoc(a, 1);
          return maskObj(Kernels.polygon(d.width, d.height, _fpts(a.list(0, 'points'))));
        },
        'polyline': (List<Object?> a) =>
            _flat(Kernels.polyline(_fpts(a.list(0, 'points')), closed: a.bool_(1))),
        'bezier': (List<Object?> a) => [
              for (final p in Kernels.bezier([for (var i = 0; i < 8; i++) a.num_(i, 'coordinate')]))
                ...[p.x, p.y]
            ],
        'flood': (List<Object?> a) {
          final x = a.int_(0, 'x'), y = a.int_(1, 'y');
          final o = a.table(2, 'options', optional: true);
          final dv = o['document'];
          final d = dv is HostObject && dv.value is Document ? dv.value as Document : _activeDoc();
          final PixelBuffer sample;
          if (o['sample'] == 'merged') {
            sample = d.composite(vectorRasterizer: Kernels.rasterizePath);
          } else {
            final l = d.layers[_layerIndex(d, o['layer'])];
            final f = d.frames[_frameIndex(d, o['frame'])];
            final cel = d.cel(l.id, f.id);
            sample = cel.image.toBuffer();
            if (cel.paths.isNotEmpty) sample.drawOver(cel.vectorRaster(Kernels.rasterizePath).toBuffer(), 0, 0);
          }
          return maskObj(Kernels.floodRegion(sample, x, y,
              tolerance: (o.numOr('tolerance', 0) / 100).clamp(0, 1).toDouble(),
              contiguous: o.boolOr('contiguous', true),
              diagonal: o.boolOr('diagonal', false)));
        },
      };

  // ----------------------------------------------------------- history
  Map<String, Object?> _history() => {
        'begin': (List<Object?> a) {
          final d = _activeDoc();
          if (manager.openTransactions.containsKey(d)) return null;
          d.history.begin(a.str(0, 'name', manifest.name));
          manager.openTransactions[d] = inst.id;
          return null;
        },
        'commit': (List<Object?> a) {
          final d = _activeDoc();
          if (manager.openTransactions.remove(d) != null) d.history.commit();
          return null;
        },
        'abort': (List<Object?> a) {
          final d = _activeDoc();
          if (manager.openTransactions.remove(d) != null) d.history.abort();
          return null;
        },
        'isOpen': (List<Object?> a) => manager.openTransactions.containsKey(host.activeDocument),
        'transaction': (List<Object?> a) {
          final d = _activeDoc();
          final name = a.str(0, 'name');
          final f = a.fn(1, 'fn');
          final r = d.history.transaction(name, () => f.callMulti(const []));
          d.notify(const PixelsChanged());
          return MultiValue(r);
        },
        'undo': (List<Object?> a) {
          _activeDoc().history.undo();
          return null;
        },
        'redo': (List<Object?> a) {
          _activeDoc().history.redo();
          return null;
        },
      };

  // ------------------------------------------------------- contributions
  void _requireDeclared(Iterable<Contribution> list, String id, String kind) {
    if (!list.any((c) => c.id == id)) {
      throw ScriptError('$kind "$id" is not declared in plugin.json');
    }
  }

  Map<String, Object?> _tools() => {
        'register': (List<Object?> a) {
          final id = a.str(0, 'id');
          _requireDeclared(manifest.tools, id, 'tool');
          final handlers = <String, ScriptFunction>{};
          a.table(1, 'handlers').forEach((k, v) {
            if (k is String && v is ScriptFunction) handlers[k] = retain(v);
          });
          inst.toolHandlers[id] = handlers;
          return null;
        },
        'options': (List<Object?> a) => manager.toolOptions(a.str(0, 'id')),
        'setOption': (List<Object?> a) {
          manager.setToolOption(a.str(0, 'id'), a.str(1, 'key'), a.arg(2));
          return null;
        },
        'select': (List<Object?> a) {
          manager.selectTool(a.str(0, 'id'));
          return null;
        },
        'active': (List<Object?> a) => manager.activeToolId,
      };

  Map<String, Object?> _commands() => {
        'register': (List<Object?> a) {
          final id = a.str(0, 'id');
          _requireDeclared(manifest.commands, id, 'command');
          inst.commands[id] = retain(a.fn(1, 'fn'));
          return null;
        },
        'run': (List<Object?> a) => manager.runCommand(a.str(0, 'id'), a.sublist(1)),
      };

  Map<String, Object?> _formats() => {
        'registerImporter': (List<Object?> a) {
          final id = a.str(0, 'id');
          _requireDeclared(manifest.importers, id, 'importer');
          inst.importers[id] = retain(a.fn(1, 'fn'));
          return null;
        },
        'registerExporter': (List<Object?> a) {
          final id = a.str(0, 'id');
          _requireDeclared(manifest.exporters, id, 'exporter');
          inst.exporters[id] = retain(a.fn(1, 'fn'));
          return null;
        },
      };

  Map<String, Object?> _overlay() => {
        'set': (List<Object?> a) {
          final items = <OverlayItem>[];
          for (final i in a.list(1, 'items', optional: true)) {
            if (i is Map) {
              final item = OverlayItem.fromScript(i.cast());
              if (item != null) items.add(item);
            }
          }
          manager.setOverlay(inst.id, a.str(0, 'key'), items);
          return null;
        },
        'clear': (List<Object?> a) {
          manager.setOverlay(inst.id, a.str(0, 'key'), const []);
          return null;
        },
      };

  Map<String, Object?> _snap() => {
        'register': (List<Object?> a) {
          inst.snapProviders[a.str(0, 'id')] = retain(a.fn(1, 'fn'));
          return null;
        },
        'point': (List<Object?> a) {
          final (x, y) = manager.snapPoint(a.num_(0, 'x'), a.num_(1, 'y'),
              source: a.arg(2) as String?, extra: a.length > 3 ? a.sublist(3) : const []);
          return MultiValue([x, y]);
        },
        'enabled': (List<Object?> a) => manager.snapEnabled,
        'setEnabled': (List<Object?> a) {
          manager.setSnapEnabled(a.bool_(0));
          return null;
        },
      };

  Map<String, Object?> _ui() => {
        'registerPanel': (List<Object?> a) {
          final id = a.str(0, 'id');
          _requireDeclared(manifest.panels, id, 'panel');
          final handlers = <String, ScriptFunction>{};
          a.table(1, 'handlers').forEach((k, v) {
            if (k is String && v is ScriptFunction) handlers[k] = retain(v);
          });
          inst.panels[id] = handlers;
          manager.refreshPanel(id);
          return null;
        },
        'refresh': (List<Object?> a) {
          manager.refreshPanel(a.str(0, 'id'));
          return null;
        },
        'dialog': (List<Object?> a) {
          final spec = a.table(0, 'spec');
          final cb = a.arg(1) is ScriptFunction ? retain(a.fn(1, 'callback')) : null;
          host.showDialog(DialogRequest(
            title: spec.strOr('title', manifest.name)!,
            okLabel: spec.strOr('ok', 'OK')!,
            fields: [
              for (final f in (spec['fields'] as List? ?? const []))
                if (f is Map) {for (final e in f.entries) e.key.toString(): e.value}
            ],
            values: {for (final e in (spec['values'] as Map? ?? const {}).entries) e.key.toString(): e.value},
            onClose: (result) {
              if (cb == null) return;
              manager.runGuarded(inst, 'dialog', () => cb.call([result]));
              cb.release();
            },
          ));
          return null;
        },
        'notify': (List<Object?> a) {
          host.notify(a.str(0, 'message'), level: a.str(1, 'level', 'info'));
          return null;
        },
        'openFile': (List<Object?> a) {
          final exts = [for (final e in a.list(0, 'extensions', optional: true)) e.toString().toLowerCase()];
          final cb = retain(a.fn(1, 'callback'));
          host.pickFile(exts, (bytes, name) {
            manager.runGuarded(inst, 'openFile', () => cb.call([bytes, name]));
            cb.release();
            manager.commitOpenTransactions();
            host.requestRepaint();
          });
          return null;
        },
        'saveFile': (List<Object?> a) {
          host.saveFile(ByteString.toBytes(a.str(0, 'bytes')), a.str(1, 'name', 'untitled'));
          return null;
        },
        'textEditor': (List<Object?> a) {
          final spec = a.table(0, 'spec');
          final cb = retain(a.fn(1, 'callback'));
          host.editRichText(TextEditRequest(
            x: spec.numOr('x', 0).toDouble(),
            y: spec.numOr('y', 0).toDouble(),
            runs: _runs(spec['runs']),
            layerIndex: spec['layer'] is num ? _toInt(spec['layer']) - 1 : null,
            onDone: (result) {
              manager.runGuarded(inst, 'textEditor', () => cb.call([result]));
              cb.release();
              manager.commitOpenTransactions();
              host.requestRepaint();
            },
          ));
          return null;
        },
      };

  Map<String, Object?> _settings() => {
        'get': (List<Object?> a) => inst.settings[a.str(0, 'key')] ?? a.arg(1),
        'set': (List<Object?> a) {
          final v = a.arg(1);
          if (v is ScriptFunction || v is HostObject) throw ScriptError('settings values must be plain data');
          inst.settings[a.str(0, 'key')] = _plain(v);
          manager.savePluginSettings(inst);
          return null;
        },
      };

  Map<String, Object?> _events() => {
        'on': (List<Object?> a) {
          (inst.eventHandlers[a.str(0, 'event')] ??= []).add(retain(a.fn(1, 'fn')));
          return null;
        },
        'emit': (List<Object?> a) {
          manager.emit(a.str(0, 'event'), a.sublist(1));
          return null;
        },
      };

  Map<String, Object?> _timer() => {
        'every': (List<Object?> a) => manager.startTimer(inst, a.int_(0, 'ms'), true, retain(a.fn(1, 'fn'))),
        'after': (List<Object?> a) => manager.startTimer(inst, a.int_(0, 'ms'), false, retain(a.fn(1, 'fn'))),
        'cancel': (List<Object?> a) {
          manager.cancelTimer(inst, a.int_(0, 'id'));
          return null;
        },
      };

  Map<String, Object?> _clipboard() => {
        'set': (List<Object?> a) {
          manager.clipboard = ClipboardData(a.obj<PixelBuffer>(0, 'Image').clone(), a.int_(1, 'x', 0), a.int_(2, 'y', 0));
          manager.changed();
          return null;
        },
        'get': (List<Object?> a) {
          final c = manager.clipboard;
          return c == null ? null : MultiValue([imageObj(c.image.clone()), c.x, c.y]);
        },
        'hasImage': (List<Object?> a) => manager.clipboard != null,
      };

  // ---------------------------------------------------------------- io
  MethodTable _readerMethods() {
    ByteReader self(List<Object?> a) => a.obj<ByteReader>(0, 'Reader');
    int read(ByteReader r, int n, int Function(int off) f) {
      r.need(n);
      final v = f(r.pos);
      r.pos += n;
      return v;
    }

    return {
      'u8': (a) => read(self(a), 1, (o) => self(a).data[o]),
      'i8': (a) => read(self(a), 1, (o) => self(a).view.getInt8(o)),
      'u16': (a) => read(self(a), 2, (o) => self(a).view.getUint16(o, self(a).endian)),
      'i16': (a) => read(self(a), 2, (o) => self(a).view.getInt16(o, self(a).endian)),
      'u32': (a) => read(self(a), 4, (o) => self(a).view.getUint32(o, self(a).endian)),
      'i32': (a) => read(self(a), 4, (o) => self(a).view.getInt32(o, self(a).endian)),
      'f32': (a) {
        final r = self(a);
        r.need(4);
        final v = r.view.getFloat32(r.pos, r.endian);
        r.pos += 4;
        return v;
      },
      'bytes': (a) {
        final r = self(a);
        final n = a.int_(1, 'n');
        r.need(n);
        final s = ByteString.fromBytes(Uint8List.sublistView(r.data, r.pos, r.pos + n));
        r.pos += n;
        return s;
      },
      'string': (a) {
        final r = self(a);
        final n = a.int_(1, 'n');
        r.need(n);
        final s = utf8.decode(Uint8List.sublistView(r.data, r.pos, r.pos + n), allowMalformed: true);
        r.pos += n;
        return s;
      },
      'cstring': (a) {
        final r = self(a);
        final start = r.pos;
        while (r.pos < r.data.length && r.data[r.pos] != 0) {
          r.pos++;
        }
        final s = utf8.decode(Uint8List.sublistView(r.data, start, r.pos), allowMalformed: true);
        if (r.pos < r.data.length) r.pos++;
        return s;
      },
      'pos': (a) => self(a).pos,
      'seek': (a) {
        final r = self(a);
        r.pos = a.int_(1, 'pos').clamp(0, r.data.length);
        return null;
      },
      'skip': (a) {
        final r = self(a);
        r.pos = (r.pos + a.int_(1, 'n')).clamp(0, r.data.length);
        return null;
      },
      'size': (a) => self(a).data.length,
      'remaining': (a) => self(a).data.length - self(a).pos,
      'eof': (a) => self(a).pos >= self(a).data.length,
      'bigEndian': (a) {
        self(a).endian = a.bool_(1, true) ? Endian.big : Endian.little;
        return null;
      },
    };
  }

  MethodTable _writerMethods() {
    ByteWriter self(List<Object?> a) => a.obj<ByteWriter>(0, 'Writer');
    return {
      'u8': (a) {
        self(a).builder.addByte(a.int_(1, 'v') & 0xFF);
        return null;
      },
      'i8': (a) => self(a).add(1, (b) => b.setInt8(0, a.int_(1, 'v'))),
      'u16': (a) => self(a).add(2, (b) => b.setUint16(0, a.int_(1, 'v') & 0xFFFF, self(a).endian)),
      'i16': (a) => self(a).add(2, (b) => b.setInt16(0, a.int_(1, 'v'), self(a).endian)),
      'u32': (a) => self(a).add(4, (b) => b.setUint32(0, a.int_(1, 'v') & 0xFFFFFFFF, self(a).endian)),
      'i32': (a) => self(a).add(4, (b) => b.setInt32(0, a.int_(1, 'v'), self(a).endian)),
      'f32': (a) => self(a).add(4, (b) => b.setFloat32(0, a.num_(1, 'v'), self(a).endian)),
      'bytes': (a) {
        self(a).builder.add(ByteString.toBytes(a.str(1, 'bytes')));
        return null;
      },
      'string': (a) {
        self(a).builder.add(utf8.encode(a.str(1, 's')));
        return null;
      },
      'zeros': (a) {
        self(a).builder.add(Uint8List(a.int_(1, 'n').clamp(0, 1 << 28)));
        return null;
      },
      'size': (a) => self(a).builder.length,
      'data': (a) => ByteString.fromBytes(self(a).builder.toBytes()),
      'bigEndian': (a) {
        self(a).endian = a.bool_(1, true) ? Endian.big : Endian.little;
        return null;
      },
    };
  }

  Map<String, Object?> _io() => {
        'reader': (List<Object?> a) {
          final r = ByteReader(ByteString.toBytes(a.str(0, 'bytes')));
          if (a.arg(1) == 'big') r.endian = Endian.big;
          return HostObject('Reader', r);
        },
        'writer': (List<Object?> a) {
          final w = ByteWriter();
          if (a.arg(0) == 'big') w.endian = Endian.big;
          return HostObject('Writer', w);
        },
        'inflate': (List<Object?> a) => _bytesOp(a, (b) => Codec.inflate(b, zlib: a.bool_(1, true))),
        'deflate': (List<Object?> a) => _bytesOp(a, (b) => Codec.deflate(b, zlib: a.bool_(1, true))),
        'crc32': (List<Object?> a) => Codec.crc32(ByteString.toBytes(a.str(0, 'bytes'))),
        'zip': (List<Object?> a) {
          final archive = Archive();
          a.table(0, 'files').forEach((k, v) {
            final b = ByteString.toBytes(v is String ? v : '');
            archive.addFile(ArchiveFile(k.toString(), b.length, b));
          });
          return ByteString.fromBytes(ZipEncoder().encodeBytes(archive));
        },
        'unzip': (List<Object?> a) {
          try {
            final archive = ZipDecoder().decodeBytes(ByteString.toBytes(a.str(0, 'bytes')));
            return {
              for (final f in archive.files)
                if (f.isFile) f.name: ByteString.fromBytes(f.content)
            };
          } catch (e) {
            return MultiValue([null, 'invalid zip: $e']);
          }
        },
      };

  Object? _bytesOp(List<Object?> a, Uint8List Function(Uint8List) f) {
    try {
      return ByteString.fromBytes(f(ByteString.toBytes(a.str(0, 'bytes'))));
    } on ScriptError {
      rethrow;
    } catch (e) {
      throw ScriptError('compression error: $e');
    }
  }

  // -------------------------------------------------------------- codec
  Map<String, Object?> _codec() => {
        'decode': (List<Object?> a) {
          final bytes = ByteString.toBytes(a.str(0, 'bytes'));
          DecodedImage? d;
          try {
            d = Codec.decode(bytes, format: a.arg(1) as String?);
          } catch (e) {
            return MultiValue([null, 'decode failed: $e']);
          }
          if (d == null) return const MultiValue([null, 'unrecognised image data']);
          return {
            'width': d.width,
            'height': d.height,
            'frames': [for (final f in d.frames) imageObj(f)],
            'durations': d.durations,
          };
        },
        'encode': (List<Object?> a) {
          final v = a.arg(0);
          final frames = <PixelBuffer>[
            if (v is HostObject && v.value is PixelBuffer) v.value as PixelBuffer,
            if (v is List)
              for (final e in v)
                if (e is HostObject && e.value is PixelBuffer) e.value as PixelBuffer,
          ];
          if (frames.isEmpty) throw ScriptError('codec.encode: no images given');
          final o = a.table(2, 'options', optional: true);
          final durations = (o['durations'] as List?)?.map(_toInt).toList();
          try {
            return ByteString.fromBytes(Codec.encode(frames, a.str(1, 'format'),
                durations: durations, quality: o.intOr('quality', 90), loop: o.intOr('loop', 0)));
          } on ArgumentError catch (e) {
            throw ScriptError('${e.message}');
          }
        },
        'formats': (List<Object?> a) => {'decode': Codec.decodableFormats, 'encode': Codec.encodableFormats},
      };

  // --------------------------------------------------------------- json
  Map<String, Object?> _json() => {
        'encode': (List<Object?> a) => a.bool_(1)
            ? const JsonEncoder.withIndent('  ').convert(_plain(a.arg(0)))
            : jsonEncode(_plain(a.arg(0))),
        'decode': (List<Object?> a) {
          try {
            return jsonDecode(a.str(0, 'json'));
          } on FormatException catch (e) {
            return MultiValue([null, e.message]);
          }
        },
      };

  static Object? _plain(Object? v) => switch (v) {
        Map m => {for (final e in m.entries) e.key.toString(): _plain(e.value)},
        List l => [for (final e in l) _plain(e)],
        ScriptFunction() || HostObject() => null,
        _ => v,
      };
}
