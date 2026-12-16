import 'dart:typed_data';

import 'package:constable_core/constable_core.dart';
import 'package:test/test.dart';

void main() {
  group('Rgba', () {
    test('blend opaque and transparent', () {
      expect(Rgba.blend(Rgba.white, 0xFFFF0000), 0xFFFF0000);
      expect(Rgba.blend(0xFF00FF00, 0x00FF0000), 0xFF00FF00);
      expect(Rgba.blend(0, 0x80FF0000), 0x80FF0000);
      final half = Rgba.blend(0xFF000000, 0x80FFFFFF);
      expect(Rgba.a(half), 255);
      expect(Rgba.r(half), closeTo(128, 1));
    });
    test('hex round trip', () {
      expect(Rgba.parseHex('#FF8800'), 0xFFFF8800);
      expect(Rgba.toHex(0x80112233), '#80112233');
    });
  });

  group('TiledImage', () {
    test('sparse set/get and dirty', () {
      final img = TiledImage(100, 70);
      expect(img.get(99, 69), 0);
      img.set(99, 69, 0xFF123456);
      expect(img.get(99, 69), 0xFF123456);
      expect(img.tileIndices.length, 1);
      expect(img.takeDirty(), const IRect(99, 69, 100, 70));
      img.set(5, 5, 0);
      expect(img.tileIndices.length, 1, reason: 'writing transparent does not allocate');
    });
  });

  group('History', () {
    test('undo/redo pixel edits', () {
      final doc = Document(width: 16, height: 16);
      final layer = doc.activeLayer!;
      doc.history.transaction('draw', () {
        doc.cel(layer.id, doc.activeFrame.id).image.set(1, 1, 0xFFFF0000);
      });
      expect(doc.activeCel!.image.get(1, 1), 0xFFFF0000);
      doc.history.undo();
      expect(doc.activeCel!.image.get(1, 1), 0);
      doc.history.redo();
      expect(doc.activeCel!.image.get(1, 1), 0xFFFF0000);
    });

    test('structure + pixels in one transaction', () {
      final doc = Document(width: 8, height: 8);
      doc.history.transaction('combo', () {
        doc.activeCel!.image.set(0, 0, 0xFF00FF00);
        final l = doc.addLayer();
        doc.cel(l.id, doc.activeFrame.id).image.set(2, 2, 0xFF0000FF);
      });
      expect(doc.layers.length, 2);
      doc.history.undo();
      expect(doc.layers.length, 1);
      expect(doc.activeCel!.image.get(0, 0), 0);
      doc.history.redo();
      expect(doc.layers.length, 2);
      expect(doc.cel(doc.layers[0].id, doc.activeFrame.id).image.get(0, 0), 0xFF00FF00);
      expect(doc.cel(doc.layers[1].id, doc.activeFrame.id).image.get(2, 2), 0xFF0000FF);
    });

    test('abort reverts', () {
      final doc = Document(width: 8, height: 8);
      expect(
          () => doc.history.transaction('fail', () {
                doc.activeCel!.image.set(3, 3, 0xFFFFFFFF);
                throw StateError('x');
              }),
          throwsStateError);
      expect(doc.activeCel!.image.get(3, 3), 0);
      expect(doc.history.canUndo, isFalse);
    });

    test('selection undo', () {
      final doc = Document(width: 8, height: 8);
      doc.setSelection(Mask(8, 8)..set(1, 1));
      expect(doc.hasSelection, isTrue);
      doc.history.undo();
      expect(doc.hasSelection, isFalse);
    });

    test('vector undo', () {
      final doc = Document(width: 8, height: 8);
      final l = doc.activeLayer!, f = doc.activeFrame;
      doc.history.transaction('path', () {
        doc.beginVectorEdit(l.id, f.id);
        doc.cel(l.id, f.id).paths.add(VectorPath(id: 'p1', nodes: [PathNode(0, 0), PathNode(4, 4)]));
      });
      expect(doc.cel(l.id, f.id).paths.length, 1);
      doc.history.undo();
      expect(doc.cel(l.id, f.id).paths, isEmpty);
    });
  });

  group('Kernels', () {
    test('line endpoints', () {
      final pts = Kernels.line(0, 0, 5, 2);
      expect(pts.first, (x: 0, y: 0));
      expect(pts.last, (x: 5, y: 2));
      expect(pts.length, 6);
    });

    test('pixel perfect removes L corners', () {
      final pts = [(x: 0, y: 0), (x: 1, y: 0), (x: 1, y: 1), (x: 2, y: 1)];
      expect(Kernels.pixelPerfect(pts), [(x: 0, y: 0), (x: 1, y: 1), (x: 2, y: 1)]);
    });

    test('brush shapes', () {
      expect(Kernels.brushShape('square', 1), [(x: 0, y: 0)]);
      expect(Kernels.brushShape('square', 3).length, 9);
      expect(Kernels.brushShape('circle', 5).length, lessThan(25));
    });

    test('flood fill contiguous vs global with tolerance', () {
      final buf = PixelBuffer(5, 1);
      buf.data.setAll(0, [0xFF000000, 0xFF000000, 0xFFFFFFFF, 0xFF000000, 0xFF050505]);
      final c = Kernels.floodRegion(buf, 0, 0);
      expect(c.count, 2);
      final g = Kernels.floodRegion(buf, 0, 0, contiguous: false);
      expect(g.count, 3);
      final t = Kernels.floodRegion(buf, 0, 0, contiguous: false, tolerance: 0.05);
      expect(t.count, 4);
    });

    test('rect and ellipse masks', () {
      expect(Kernels.rect(10, 10, 1, 1, 4, 4).count, 12);
      expect(Kernels.rect(10, 10, 1, 1, 4, 4, filled: true).count, 16);
      final e = Kernels.ellipse(20, 20, 0, 0, 9, 9, filled: true);
      expect(e.contains(5, 5), isTrue);
      expect(e.contains(0, 0), isFalse);
      final eo = Kernels.ellipse(20, 20, 0, 0, 9, 9);
      expect(eo.contains(5, 5), isFalse);
      expect(eo.contains(0, 5), isTrue);
    });

    test('polygon fill', () {
      final m = Kernels.polygon(10, 10, const [Point2(0, 0), Point2(4, 0), Point2(4, 4), Point2(0, 4)]);
      expect(m.count, 16);
    });

    test('vector rasterize closed filled path', () {
      final img = TiledImage(10, 10);
      Kernels.rasterizePath(
          VectorPath(id: 'a', closed: true, fillColor: 0xFFFF0000, strokeColor: 0xFF000000, nodes: [
            PathNode(1, 1), PathNode(8, 1), PathNode(8, 8), PathNode(1, 8),
          ]),
          img);
      expect(img.get(4, 4), 0xFFFF0000);
      expect(img.get(1, 1), 0xFF000000);
      expect(img.get(0, 0), 0);
    });
  });

  group('Mask', () {
    test('combine ops', () {
      final a = Mask(4, 1)..set(0, 0)..set(1, 0);
      final b = Mask(4, 1)..set(1, 0)..set(2, 0);
      expect(a.combine(b, MaskOp.add).count, 3);
      expect(a.combine(b, MaskOp.subtract).count, 1);
      expect(a.combine(b, MaskOp.intersect).count, 1);
      expect(a.combine(b, MaskOp.replace).count, 2);
      expect(a.bounds, const IRect(0, 0, 2, 1));
    });
  });

  group('Document', () {
    test('composite respects visibility and opacity', () {
      final doc = Document(width: 2, height: 1);
      doc.activeCel!.image.set(0, 0, 0xFFFF0000);
      final top = doc.addLayer();
      doc.cel(top.id, doc.activeFrame.id).image.set(0, 0, 0xFF0000FF);
      expect(doc.composite().get(0, 0), 0xFF0000FF);
      doc.updateLayer(1, (l) => l.visible = false);
      expect(doc.composite().get(0, 0), 0xFFFF0000);
    });

    test('frames duplicate and remove', () {
      final doc = Document(width: 4, height: 4);
      doc.activeCel!.image.set(1, 1, 0xFF00FF00);
      doc.addFrame(duplicate: true);
      expect(doc.frames.length, 2);
      expect(doc.activeCel!.image.get(1, 1), 0xFF00FF00);
      doc.removeFrame(1);
      expect(doc.frames.length, 1);
      doc.history.undo();
      expect(doc.frames.length, 2);
    });

    test('project round trip', () {
      final doc = Document(width: 20, height: 10, name: 'rt');
      doc.activeCel!.image.set(3, 4, 0xFF336699);
      final v = doc.addLayer(type: LayerType.vector);
      doc.cel(v.id, doc.activeFrame.id).paths.add(VectorPath(id: 'p', nodes: [PathNode(1, 1), PathNode(5, 5)]));
      doc.addFrame();
      final bytes = ProjectFormat.encode(doc);
      final back = ProjectFormat.decode(bytes);
      expect(back.width, 20);
      expect(back.layers.length, 2);
      expect(back.frames.length, 2);
      expect(back.cel(back.layers[0].id, back.frames[0].id).image.get(3, 4), 0xFF336699);
      expect(back.cel(back.layers[1].id, back.frames[0].id).paths.single.nodes.length, 2);
      expect(back.layers[1].type, LayerType.vector);
    });
  });

    test('blend modes composite and persist on layers', () {
      // channel math
      final mult = BlendModes.mode('multiply')!;
      expect(mult(0xFF808080, 0xFF808080) & 0xFFFFFF, 0x404040);
      final screen = BlendModes.mode('screen')!;
      expect(screen(0xFF808080, 0xFF808080) >> 16 & 0xFF, 192);
      final diff = BlendModes.mode('difference')!;
      expect(diff(0xFF808080, 0xFF202020) >> 16 & 0xFF, 96);
      // transparent source changes nothing
      expect(mult(0xFF123456, 0x00000000), 0xFF123456);
      // over transparent dst the blend falls back to the source colour —
      // formulas evaluated against dst RGB 0 must not darken the source
      expect(mult(0, 0xFF40C080), 0xFF40C080);
      expect(BlendModes.mode('subtract')!(0, 0xFF40C080), 0xFF40C080);
      expect(BlendModes.mode('overlay')!(0, 0xFF40C080), 0xFF40C080);
      expect(BlendModes.mode('burn')!(0, 0xFF40C080), 0xFF40C080);

      // document composite honours the layer mode
      final d = Document(width: 2, height: 1);
      d.activeCel!.image.set(0, 0, 0xFF808080);
      d.activeCel!.image.set(1, 0, 0xFF000000);
      final l2 = d.addLayer(name: 'top');
      d.cel(l2.id, d.activeFrame.id).image.set(0, 0, 0xFF808080);
      d.cel(l2.id, d.activeFrame.id).image.set(1, 0, 0xFFFF0000);
      l2.blendMode = 'multiply';
      expect(d.composite().get(0, 0), 0xFF404040);
      l2.blendMode = 'addition';
      expect(d.composite().get(1, 0), 0xFFFF0000); // black + red

      // round-trips through project json
      expect(Layer.fromJson(l2.toJson()).blendMode, 'addition');
      expect(Layer.fromJson({'id': 'x'}).blendMode, 'normal');

      // plugin-registered mode
      BlendModes.register('half', (dst, src) => Rgba.blend(dst, src, 128));
      expect(BlendModes.names, contains('half'));
      l2.blendMode = 'half';
      expect(d.composite().get(0, 0), isNot(0xFF404040));
      BlendModes.unregister('half');
      expect(BlendModes.names, isNot(contains('half')));
    });

  group('Codec', () {
    test('png and gif round trip', () {
      final a = PixelBuffer(3, 2)..set(0, 0, 0xFFFF0000)..set(2, 1, 0xFF00FF00);
      final png = Codec.encode([a], 'png');
      final d = Codec.decode(png)!;
      expect(d.frames.single.get(0, 0), 0xFFFF0000);
      expect(d.frames.single.get(1, 0), 0);
      final b = a.clone()..set(1, 1, 0xFF0000FF);
      final gif = Codec.encode([a, b], 'gif', durations: [120, 200]);
      final g = Codec.decode(gif, format: 'gif')!;
      expect(g.frames.length, 2);
      expect(g.durations, [120, 200]);
      expect(g.frames[1].get(1, 1), 0xFF0000FF);
    });

    test('deflate/inflate/crc', () {
      final data = _ascii('hello hello hello');
      expect(Codec.inflate(Codec.deflate(data)), data);
      expect(Codec.crc32(_ascii('123456789')), 0xCBF43926);
    });
  });
}

Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);
