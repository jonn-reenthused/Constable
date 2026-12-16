import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

void main() {
  group('select', () {
    test('rectangle select with modes', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.plugins.selectTool('select.rect');
      host.drag([(1, 1), (4, 4)]);
      expectNoErrors(host);
      expect(doc.selection!.count, 9);
      host.drag([(3, 3), (6, 6)], shift: true);
      expect(doc.selection!.count, 9 + 9 - 1);
      host.drag([(1, 1), (2, 2)], alt: true);
      expect(doc.selection!.contains(1, 1), isFalse);
      host.click(10, 10);
      expect(doc.hasSelection, isFalse);
    });

    test('polygon select closes on first point', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.plugins.selectTool('select.polygon');
      host.click(0, 0);
      host.click(8, 0);
      host.click(8, 8);
      host.click(0, 8);
      host.click(0, 0);
      expectNoErrors(host);
      expect(doc.selection!.count, greaterThan(40));
    });

    test('magic wand and colour select', () {
      final host = bundledHost(width: 4, height: 1);
      final doc = host.activeDocument!;
      doc.img
        ..set(0, 0, 0xFFFF0000)
        ..set(2, 0, 0xFFFF0000);
      host.plugins.selectTool('select.wand');
      host.click(0, 0);
      expect(doc.selection!.count, 1);
      host.plugins.selectTool('select.color');
      host.click(0, 0);
      expect(doc.selection!.count, 2);
      expectNoErrors(host);
    });

    test('move tool moves selected pixels as one undo step', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.img.set(2, 2, 0xFF00FF00);
      doc.setSelection(Mask(16, 16)..set(2, 2));
      host.plugins.selectTool('move');
      host.drag([(2, 2), (4, 3), (5, 5)]);
      expectNoErrors(host);
      expect(px(host, 2, 2), 0);
      expect(px(host, 5, 5), 0xFF00FF00);
      expect(doc.selection!.contains(5, 5), isTrue);
      doc.history.undo();
      expect(px(host, 2, 2), 0xFF00FF00);
      expect(px(host, 5, 5), 0);
    });

    test('copy, paste and crop commands', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.img.set(3, 3, 0xFF0000FF);
      doc.setSelection(Mask(16, 16)..fillRect(const IRect(2, 2, 6, 6)));
      expect(host.plugins.runCommand('edit.copy'), isTrue);
      expect(host.plugins.clipboard!.x, 3);
      host.plugins.runCommand('edit.pasteLayer');
      expectNoErrors(host);
      expect(doc.layers.length, 2);
      expect(px(host, 3, 3), 0xFF0000FF);
      expect(host.plugins.activeToolId, 'move');
      doc.setSelection(Mask(16, 16)..fillRect(const IRect(2, 2, 6, 6)));
      host.plugins.runCommand('image.crop');
      expect(doc.width, 4);
      expect(px(host, 1, 1), 0xFF0000FF);
      doc.history.undo();
      expect(doc.width, 16);
    });
  });

  group('shapes', () {
    test('rectangle outline and filled with constrain', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFFFF0000;
      host.plugins.selectTool('shape.rect');
      host.drag([(1, 1), (5, 3)]);
      expectNoErrors(host);
      expect(px(host, 1, 1), 0xFFFF0000);
      expect(px(host, 5, 3), 0xFFFF0000);
      expect(px(host, 3, 2), 0);
      host.plugins.setToolOption('shape.rect', 'style', 'filled');
      host.drag([(8, 8), (10, 9)], shift: true);
      expect(px(host, 10, 10), 0xFFFF0000, reason: 'constrained to a square');
      expect(px(host, 9, 9), 0xFFFF0000);
    });

    test('line and ellipse', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFF00FF00;
      host.plugins.selectTool('shape.line');
      host.drag([(0, 0), (7, 7)]);
      expect(px(host, 4, 4), 0xFF00FF00);
      host.plugins.selectTool('shape.ellipse');
      host.drag([(8, 0), (15, 7)]);
      expect(px(host, 8, 4), 0xFF00FF00);
      expect(px(host, 12, 4), 0);
      expectNoErrors(host);
    });

    test('shapes on a vector layer create paths', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.addLayer(type: LayerType.vector);
      host.plugins.selectTool('shape.ellipse');
      host.drag([(2, 2), (10, 8)]);
      expectNoErrors(host);
      final cel = doc.activeCel!;
      expect(cel.paths.single.nodes.length, 4);
      expect(cel.paths.single.closed, isTrue);
      expect(cel.image.isEmpty, isTrue);
    });
  });

  group('grid', () {
    test('overlay and snapping', () {
      final host = bundledHost();
      expect(host.plugins.overlayItems.whereType<OverlayGrid>().length, 1, reason: 'pixel grid on by default');
      host.plugins.runCommand('grid.toggle');
      expect(host.plugins.overlayItems.whereType<OverlayGrid>().length, 2);
      host.plugins.runCommand('grid.toggleSnap');
      expect(host.plugins.snapEnabled, isTrue);
      // default snapTo = cells: centre pixel of the containing 16px cell
      expect(host.plugins.snapPoint(9.3, 22.0), (7.0, 23.0));
      host.dialogResponder = (r) => {...r.values, 'snapTo': 'lines'};
      host.plugins.runCommand('grid.settings');
      expect(host.plugins.snapPoint(9.3, 22.0), (16.0, 16.0));
      // brush source always lands on a cell anchor (origin + caller offset)
      expect(host.plugins.snapPoint(9.3, 22.0, source: 'brush', extra: [3, 3]), (3.0, 19.0));
      expectNoErrors(host);
    });

    test('cells snap fills the cell with a matching brush', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      host.dialogResponder = (r) => {...r.values, 'width': 8, 'height': 8, 'snapTo': 'cells'};
      host.plugins.runCommand('grid.settings');
      host.plugins.runCommand('grid.toggleSnap');
      host.plugins.selectTool('brush');
      host.plugins.setToolOption('brush', 'size', 8);
      host.click(9, 10); // inside cell (1,1)
      for (var y = 8; y < 16; y++) {
        for (var x = 8; x < 16; x++) {
          expect(px(host, x, y), doc.primaryColor, reason: 'cell pixel $x,$y');
        }
      }
      expect(px(host, 7, 8), 0);
      expect(px(host, 8, 7), 0);
      // A drag across cells fills whole cells, never between them.
      host.drag([(9, 10), (27, 10)]);
      for (var x = 0; x < 16; x++) {
        for (var y = 0; y < 16; y++) {
          final filled = px(host, x, y) == doc.primaryColor;
          expect(filled, x >= 8 && x <= 31 && y >= 8 && y <= 15,
              reason: 'pixel $x,$y');
        }
      }
      expectNoErrors(host);
    });

    test('settings dialog updates grid', () {
      final host = bundledHost();
      host.dialogResponder = (r) => {...r.values, 'width': 4, 'height': 4, 'show': true};
      host.plugins.runCommand('grid.settings');
      final g = host.plugins.overlayItems.whereType<OverlayGrid>().firstWhere((g) => g.w != 1);
      expect(g.w, 4);
      expectNoErrors(host);
    });
  });

  group('pen', () {
    test('draws a closed bezier path on an auto-created vector layer', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.plugins.selectTool('pen');
      host.click(2, 2);
      host.drag([(10, 2), (12, 6)]);
      host.click(6, 10);
      host.click(2, 2);
      expectNoErrors(host);
      expect(doc.activeLayer!.type, LayerType.vector);
      final p = doc.activeCel!.paths.single;
      expect(p.closed, isTrue);
      expect(p.nodes.length, 3);
      expect(p.nodes[1].outX, greaterThan(p.nodes[1].x));
      final composite = doc.composite(vectorRasterizer: Kernels.rasterizePath);
      expect(composite.get(2, 2) >>> 24, 255);
    });

    test('edit tool moves an anchor; rasterize command flattens', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.plugins.selectTool('pen');
      host.click(2, 2);
      host.click(8, 2);
      host.plugins.keyDown(const ToolEvent(key: 'Enter'));
      host.plugins.selectTool('pen.edit');
      host.drag([(8, 2), (8, 6)]);
      expectNoErrors(host);
      expect(doc.activeCel!.paths.single.nodes[1].y, 6.5);
      host.plugins.runCommand('vector.rasterize');
      expect(doc.activeLayer!.type, LayerType.pixel);
      expect(doc.activeCel!.paths, isEmpty);
      expect(px(host, 2, 2) >>> 24, 255);
    });
  });

  group('animation', () {
    test('frame commands, playback and onion skin', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.plugins.runCommand('anim.add');
      host.plugins.runCommand('anim.duplicate');
      expect(doc.frames.length, 3);
      expect(doc.activeFrameIndex, 2);
      host.plugins.runCommand('anim.onion');
      final onion = host.plugins.overlayItems.whereType<OverlayFrame>().toList();
      expect(onion.map((f) => f.frameIndex), [1]);
      host.plugins.runCommand('anim.first');
      expect(doc.activeFrameIndex, 0);
      host.plugins.runCommand('anim.play');
      host.tickTimers();
      expect(doc.activeFrameIndex, 1);
      host.tickTimers();
      host.tickTimers();
      expect(doc.activeFrameIndex, 0, reason: 'loops');
      host.plugins.runCommand('anim.play');
      expect(host.activeTimers, 0);
      expectNoErrors(host);
    });

    test('timeline panel builds and handles events', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      final schema = host.plugins.buildPanel('timeline');
      expect(schema.last['type'], 'timeline');
      host.plugins.panelEvent('timeline', 'onAction', ['add']);
      expect(doc.frames.length, 2);
      host.plugins.panelEvent('timeline', 'onChange', ['duration', 333]);
      expect(doc.activeFrame.duration, 333);
      host.plugins.panelEvent('timeline', 'onAction', ['frames', 1]);
      expect(doc.activeFrameIndex, 0);
      expectNoErrors(host);
    });
  });

  group('formats', () {
    Document sample(HostContext host) {
      final doc = host.activeDocument!;
      doc.img.set(1, 1, 0xFFFF0000);
      doc.addLayer(name: 'Top');
      doc.activeCel!.image.set(2, 3, 0x8000FF00);
      doc.addFrame(duplicate: true);
      doc.activeCel!.image.set(0, 0, 0xFF0000FF);
      doc.setFrameDuration(1, 150);
      doc.updateLayer(1, (l) => l.opacity = 200);
      return doc;
    }

    test('aseprite round trip', () {
      final host = bundledHost(width: 8, height: 6);
      final doc = sample(host);
      final bytes = host.plugins.exportDocument(doc, 'export.aseprite', const {});
      final back = host.plugins.importFile(bytes, 'x.aseprite');
      expectNoErrors(host);
      expect(back.width, 8);
      expect(back.layers.map((l) => l.name), ['Layer 1', 'Top']);
      expect(back.layers[1].opacity, 200);
      expect(back.frames.length, 2);
      expect(back.frames[1].duration, 150);
      expect(back.cel(back.layers[0].id, back.frames[0].id).image.get(1, 1), 0xFFFF0000);
      expect(back.cel(back.layers[1].id, back.frames[1].id).image.get(2, 3), 0x8000FF00);
      expect(back.cel(back.layers[1].id, back.frames[1].id).image.get(0, 0), 0xFF0000FF);
      expect(back.palette, doc.palette);
    });

    test('sprite sheet zip and json', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = sample(host);
      final zip = host.plugins.exportDocument(doc, 'spritesheet.zip', {'layout': 'horizontal', 'padding': 1, 'scale': 2});
      final archive = ZipDecoder().decodeBytes(zip);
      final png = Codec.decode(archive.files.firstWhere((f) => f.name.endsWith('.png')).content)!;
      expect(png.width, 1 + 2 * (8 + 1));
      final json = jsonDecode(utf8.decode(archive.files.firstWhere((f) => f.name.endsWith('.json')).content));
      expect((json['frames'] as List).length, 2);
      expect(json['frames'][1]['frame']['x'], 10);
      expectNoErrors(host);
    });

    test('sprite sheet import slices frames', () {
      final host = bundledHost();
      final sheet = PixelBuffer(8, 4)..set(5, 1, 0xFFFFFFFF);
      host.pickableFiles['sheet.png'] = Codec.encode([sheet], 'png');
      host.dialogResponder = (r) => {...r.values, 'w': 4, 'h': 4};
      host.plugins.runCommand('spritesheet.import');
      expectNoErrors(host);
      final doc = host.activeDocument!;
      expect(doc.frames.length, 2);
      expect(doc.cel(doc.layers[0].id, doc.frames[1].id).image.get(1, 1), 0xFFFFFFFF);
    });

    test('palettes load, preset and save', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      host.pickableFiles['p.gpl'] = utf8.encode('GIMP Palette\nName: x\n#\n255 0 0 red\n0 255 0 green\n');
      host.plugins.runCommand('palette.load');
      expect(doc.palette, [0xFFFF0000, 0xFF00FF00]);
      host.dialogResponder = (r) => {'preset': 'gameboy'};
      host.plugins.runCommand('palette.preset');
      expect(doc.palette.length, 4);
      host.dialogResponder = (r) => {'format': 'hex'};
      host.plugins.runCommand('palette.save');
      expect(utf8.decode(host.savedFiles.values.single).trim().split('\n').first, '0f380f');
      expectNoErrors(host);
    });

    test('palette library: save, apply, rename, update, delete', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.palette = [0xFFFF0000, 0xFF00FF00, 0xFF0000FF];
      // Save as…
      host.dialogResponder = (r) => {...r.values, 'name': 'Team'};
      host.plugins.panelEvent('palettes', 'onAction', ['save']);
      var fields = host.plugins.buildPanel('palettes');
      final dd = fields.firstWhere((f) => f['id'] == 'palette');
      expect((dd['options'] as List).map((o) => (o as Map)['value']), contains('Team'));
      // Apply it to a changed document.
      doc.palette = [0xFF000000];
      host.plugins.panelEvent('palettes', 'onChange', ['palette', 'Team']);
      host.plugins.panelEvent('palettes', 'onAction', ['apply']);
      expect(doc.palette, [0xFFFF0000, 0xFF00FF00, 0xFF0000FF]);
      // Rename.
      host.dialogResponder = (r) => {...r.values, 'name': 'Heroes'};
      host.plugins.panelEvent('palettes', 'onAction', ['rename']);
      // Update colours from document.
      doc.palette = [0xFF112233];
      host.plugins.panelEvent('palettes', 'onAction', ['update']);
      doc.palette = [0xFF000000];
      host.plugins.panelEvent('palettes', 'onChange', ['palette', 'Heroes']);
      host.plugins.panelEvent('palettes', 'onAction', ['apply']);
      expect(doc.palette, [0xFF112233]);
      // Delete.
      host.plugins.panelEvent('palettes', 'onAction', ['delete']);
      fields = host.plugins.buildPanel('palettes');
      final dd2 = fields.firstWhere((f) => f['id'] == 'palette');
      expect((dd2['options'] as List).map((o) => (o as Map)['value']), isNot(contains('Heroes')));
      expectNoErrors(host);
    });

    test('palette ase round-trip and import', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      // Export a saved palette as .ase, then read it back through the importer.
      doc.palette = [0xFF102030, 0xFF405060];
      host.dialogResponder = (r) => {...r.values, 'name': 'A', 'format': 'ase'};
      host.plugins.panelEvent('palettes', 'onAction', ['save']);
      host.plugins.panelEvent('palettes', 'onAction', ['export']);
      final aseBytes = host.savedFiles['A.ase'];
      expect(aseBytes, isNotNull);
      // The .ase file must open in the aseprite importer too.
      final imported = host.plugins.importFile(aseBytes!, 'A.ase');
      expect(imported.palette, [0xFF102030, 0xFF405060]);
      // And importing it into the library keeps the colours.
      host.pickableFiles['B.ase'] = aseBytes;
      host.plugins.panelEvent('palettes', 'onAction', ['import']);
      final fields = host.plugins.buildPanel('palettes');
      final dd = fields.firstWhere((f) => f['id'] == 'palette');
      expect((dd['options'] as List).map((o) => (o as Map)['value']), contains('B'));
      doc.palette = [];
      host.plugins.panelEvent('palettes', 'onChange', ['palette', 'B']);
      host.plugins.panelEvent('palettes', 'onAction', ['apply']);
      expect(doc.palette, [0xFF102030, 0xFF405060]);
      expectNoErrors(host);
    });

    test('palette panel doubles as the colour panel', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.palette = [0xFFFF0000, 0xFF00FF00];
      // Left click on a swatch sets primary, right click sets secondary.
      host.plugins.panelEvent('palettes', 'onAction', ['colors', {'index': 2, 'color': 0xFF00FF00}]);
      expect(doc.primaryColor, 0xFF00FF00);
      host.plugins
          .panelEvent('palettes', 'onAction', ['colors', {'index': 1, 'color': 0xFFFF0000, 'secondary': true}]);
      expect(doc.secondaryColor, 0xFFFF0000);
      // Add the primary colour to the document palette.
      doc.primaryColor = 0xFF0000FF;
      host.plugins.panelEvent('palettes', 'onAction', ['addswatch']);
      expect(doc.palette, [0xFFFF0000, 0xFF00FF00, 0xFF0000FF]);
      // Edit the last clicked swatch via the colour dialog.
      host.plugins.panelEvent('palettes', 'onAction', ['colors', {'index': 1, 'color': 0xFFFF0000}]);
      host.dialogResponder = (r) => {...r.values, 'c': 0xFF123456};
      host.plugins.panelEvent('palettes', 'onAction', ['editswatch']);
      expect(doc.palette[0], 0xFF123456);
      // Remove the last clicked swatch.
      host.plugins.panelEvent('palettes', 'onAction', ['colors', {'index': 2, 'color': 0xFF00FF00}]);
      host.plugins.panelEvent('palettes', 'onAction', ['removeswatch']);
      expect(doc.palette, isNot(contains(0xFF00FF00)));
      // Swap colours.
      host.plugins.panelEvent('palettes', 'onAction', ['swap']);
      expect(doc.primaryColor, 0xFFFF0000);
      expectNoErrors(host);
    });

    test('svg export contains paths and rects', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFFFF0000);
      doc.img.set(1, 0, 0xFFFF0000);
      final v = doc.addLayer(type: LayerType.vector);
      doc.cel(v.id, doc.activeFrame.id).paths.add(VectorPath(id: 'p', closed: true, fillColor: 0xFF0000FF,
          nodes: [PathNode(1, 1), PathNode(5, 1), PathNode(5, 5)]));
      final svg = utf8.decode(host.plugins.exportDocument(doc, 'export.svg', {'scale': 2}));
      expect(svg, contains('<rect x="0" y="0" width="2" height="1" fill="#ff0000"/>'));
      expect(svg, contains('d="M1 1 L5 1 L5 5 L1 1 Z"'));
      expectNoErrors(host);
    });
  });

  group('plugin system', () {
    test('user plugin overrides a bundled tool and can be disabled', () {
      final host = bundledHost();
      host.plugins.addPackage(PluginPackage.fromFiles({
        'plugin.json': jsonEncode({
          'id': 'me.mybrush',
          'name': 'My Brush',
          'version': '0.1.0',
          'contributes': {
            'tools': [
              {'id': 'brush', 'name': 'My Brush'}
            ]
          }
        }),
        'main.lua': '''
          local c = require("constable")
          return { activate = function()
            c.tools.register("brush", { onPointerDown = function(e)
              c.app.activeDocument():cel():set(e.x, e.y, 0xFF123456)
            end })
          end }
        ''',
      }, source: PluginSource.user));
      host.plugins.reloadAll();
      expect(host.plugins.tool('brush')!.pluginId, 'me.mybrush');
      host.plugins.selectTool('brush');
      host.click(1, 1);
      expect(px(host, 1, 1), 0xFF123456);
      host.plugins.setEnabled('me.mybrush', false);
      expect(host.plugins.tool('brush')!.pluginId, 'constable.brush');
      expectNoErrors(host);
    });

    test('runtime errors are contained and the transaction is aborted', () {
      final host = bundledHost();
      host.plugins.addPackage(PluginPackage.fromFiles({
        'plugin.json': jsonEncode({
          'id': 'bad.tool',
          'contributes': {
            'tools': [
              {'id': 'bad', 'name': 'Bad'}
            ]
          }
        }),
        'main.lua': '''
          local c = require("constable")
          c.tools.register("bad", { onPointerDown = function(e)
            c.history.begin("bad")
            c.app.activeDocument():cel():set(0, 0, 0xFFFFFFFF)
            error("kaboom")
          end })
        ''',
      }, source: PluginSource.user));
      host.plugins.reloadAll();
      host.plugins.selectTool('bad');
      host.click(0, 0);
      expect(host.errors.first, contains('kaboom'));
      expect(px(host, 0, 0), 0);
      expect(host.activeDocument!.history.inTransaction, isFalse);
    });

    test('incompatible and broken plugins are reported', () {
      final host = bundledHost();
      host.plugins.addPackage(PluginPackage.fromFiles({
        'plugin.json': jsonEncode({'id': 'future.plugin', 'apiVersion': '^2.0.0'}),
        'main.lua': '',
      }));
      host.plugins.addPackage(PluginPackage.fromFiles({
        'plugin.json': jsonEncode({'id': 'syntax.error'}),
        'main.lua': 'this is not lua',
      }));
      host.plugins.reloadAll();
      expect(host.plugins.state('future.plugin'), PluginState.incompatible);
      expect(host.plugins.state('syntax.error'), PluginState.failed);
      expect(host.plugins.state('constable.brush'), PluginState.active);
    });
  });
}
