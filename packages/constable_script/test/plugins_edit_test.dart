import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:constable_script/testing.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

void main() {
  group('blend modes', () {
    test('plugin-registered blend mode composites and is removed on reload', () {
      final host = bundledHost(width: 2, height: 1);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF808080);
      doc.img.set(1, 0, 0xFF808080);
      doc.addLayer(name: 'top');
      final src = '''
        return {
          activate = function()
            constable.blend.register("half", function(d, s)
              local r,g,b,a = constable.color.unpack(s)
              return constable.color.rgba(r, g, b, math.floor(a / 2))
            end)
            constable.commands.register("test.blend", function()
              local d = constable.app.activeDocument()
              d:updateLayer(2, { blendMode = "half" })
            end)
          end,
        }
      ''';
      host.plugins.addPackage(PluginPackage.fromFiles({
        'plugin.json': '{"id":"test.blend","name":"T","version":"1.0.0","apiVersion":"^1.0.0","main":"main.lua","contributes":{"commands":[{"id":"test.blend","name":"B","menu":"Edit"}]}}',
        'main.lua': src,
      }));
      host.plugins.reloadAll();
      expect(BlendModes.names, contains('half'));
      host.plugins.runCommand('test.blend');
      expect(doc.layers[1].blendMode, 'half');
      final c = doc.composite().get(0, 0);
      expect(c >> 24, 0xFF);
      expect(c >> 16 & 0xFF, inInclusiveRange(120, 136));
      host.plugins.setEnabled('test.blend', false); // unload → mode unregistered
      expect(BlendModes.names, isNot(contains('half')));
      expectNoErrors(host);
    });
  });

  group('eyedropper', () {
    test('picks primary and secondary, layer or merged', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(1, 1, 0xFF336699);
      doc.img.set(2, 2, 0x80FF0000); // translucent on layer
      host.plugins.selectTool('picker');
      host.click(1, 1);
      expect(doc.primaryColor, 0xFF336699);
      host.click(1, 1, button: 'secondary');
      expect(doc.secondaryColor, 0xFF336699);
      // layer sampling picks the raw layer pixel
      host.plugins.setToolOption('picker', 'sample', 'layer');
      host.click(2, 2);
      expect(doc.primaryColor, 0x80FF0000);
      // merged composites it over transparency → keeps the same value
      host.plugins.setToolOption('picker', 'sample', 'merged');
      host.click(2, 2);
      expect(doc.primaryColor, 0x80FF0000);
      // transparent pixel: nothing picked
      host.click(0, 0);
      expect(doc.primaryColor, 0x80FF0000);
      expectNoErrors(host);
    });

    test('alt-click on the brush samples the merged colour', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(1, 1, 0xFF00FF7F);
      host.plugins.selectTool('brush');
      host.click(1, 1, alt: true);
      expect(doc.primaryColor, 0xFF00FF7F);
      expect(px(host, 1, 1), 0xFF00FF7F); // unchanged, not painted
      expectNoErrors(host);
    });
  });

  group('selection modify', () {
    HeadlessHost withSelection() {
      final host = bundledHost(width: 16, height: 16);
      host.activeDocument!.setSelection(Mask(16, 16)..fillRect(IRect.ltwh(4, 4, 6, 6)));
      return host;
    }

    test('grow expands the mask', () {
      final host = withSelection();
      host.dialogResponder = (r) => {...r.values, 'px': 2};
      host.plugins.runCommand('select.grow');
      final sel = host.activeDocument!.selection!;
      expect(sel.count, 100); // 6+4 = 10×10
      expect(sel.contains(2, 6), isTrue);
      expect(sel.contains(1, 6), isFalse);
      expectNoErrors(host);
    });

    test('contract shrinks the mask', () {
      final host = withSelection();
      host.dialogResponder = (r) => {...r.values, 'px': 2};
      host.plugins.runCommand('select.shrink');
      final sel = host.activeDocument!.selection!;
      expect(sel.contains(4, 4), isFalse);
      expect(sel.contains(6, 6), isTrue);
      expect(sel.count, 4); // 2×2
      expectNoErrors(host);
    });

    test('border leaves a ring', () {
      final host = withSelection();
      host.dialogResponder = (r) => {...r.values, 'px': 1};
      host.plugins.runCommand('select.border');
      final sel = host.activeDocument!.selection!;
      expect(sel.contains(7, 7), isFalse); // interior removed
      expect(sel.contains(4, 6), isTrue); // outer ring kept
      expectNoErrors(host);
    });

    test('feather softens edges', () {
      final host = withSelection();
      host.dialogResponder = (r) => {...r.values, 'px': 2};
      host.plugins.runCommand('select.feather');
      final sel = host.activeDocument!.selection!;
      expect(sel.get(6, 6), 255); // centre stays solid
      final edge = sel.get(4, 4);
      expect(edge, greaterThan(0));
      expect(edge, lessThan(255));
      expectNoErrors(host);
    });

    test('no selection warns', () {
      final host = bundledHost();
      host.plugins.runCommand('select.grow');
      expect(host.notifications.any((n) => n.contains('selection')), isTrue);
      expectNoErrors(host);
    });
  });

  group('gradient', () {
    test('linear drag fills with an interpolated gradient', () {
      final host = bundledHost(width: 8, height: 4);
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFF000000;
      doc.secondaryColor = 0xFFFFFFFF;
      host.plugins.selectTool('gradient');
      host.drag([(0, 1), (7, 1)]);
      final left = px(host, 0, 1), right = px(host, 7, 1), mid = px(host, 4, 1);
      expect(left >> 16 & 0xFF, lessThan(mid >> 16 & 0xFF));
      expect(mid >> 16 & 0xFF, lessThan(right >> 16 & 0xFF));
      expectNoErrors(host);
    });

    test('ordered dither quantizes to the document palette', () {
      final host = bundledHost(width: 8, height: 4);
      final doc = host.activeDocument!;
      doc.palette = [0xFF000000, 0xFFFFFFFF];
      host.plugins.selectTool('gradient');
      host.plugins.setToolOption('gradient', 'dither', 'ordered');
      host.drag([(0, 1), (7, 1)]);
      for (var x = 0; x < 8; x++) {
        final c = px(host, x, 1);
        expect(c == 0xFF000000 || c == 0xFFFFFFFF, isTrue,
            reason: 'pixel $x = ${c.toRadixString(16)}');
      }
      expect(px(host, 0, 1), 0xFF000000);
      expect(px(host, 7, 1), 0xFFFFFFFF);
      expectNoErrors(host);
    });

    test('escape cancels the drag preview', () {
      final host = bundledHost(width: 8, height: 4);
      host.plugins.selectTool('gradient');
      host.plugins.pointerDown(ToolEvent(x: 0.5, y: 0.5));
      expect(host.plugins.keyDown(ToolEvent(key: 'Escape')), isTrue);
      host.plugins.pointerUp(ToolEvent(x: 7.5, y: 0.5));
      expect(px(host, 4, 1), 0);
      expectNoErrors(host);
    });
  });

  group('transform', () {
    test('move drag relocates the lifted pixels on Enter', () {
      final host = bundledHost(width: 32, height: 32);
      final doc = host.activeDocument!;
      doc.img.set(4, 4, 0xFFFF0000);
      doc.img.set(5, 4, 0xFF00FF00);
      host.plugins.selectTool('transform');
      // drag the whole layer right by 2, from clear interior space
      host.drag([(16, 16), (18, 16)]);
      expect(px(host, 4, 4), 0); // source cleared
      expect(host.plugins.keyDown(ToolEvent(key: 'Enter')), isTrue);
      expect(px(host, 6, 4), 0xFFFF0000);
      expect(px(host, 7, 4), 0xFF00FF00);
      expectNoErrors(host);
    });

    test('escape restores the source', () {
      final host = bundledHost(width: 32, height: 32);
      final doc = host.activeDocument!;
      doc.img.set(4, 4, 0xFFFF0000);
      host.plugins.selectTool('transform');
      host.drag([(16, 16), (18, 16)]);
      expect(px(host, 4, 4), 0);
      expect(host.plugins.keyDown(ToolEvent(key: 'Escape')), isTrue);
      expect(px(host, 4, 4), 0xFFFF0000);
      expectNoErrors(host);
    });

    test('corner drag scales the image', () {
      final host = bundledHost(width: 32, height: 32);
      final doc = host.activeDocument!;
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          doc.img.set(x, y, 0xFF0000FF);
        }
      }
      doc.setSelection(Mask(32, 32)..fillRect(IRect.ltwh(0, 0, 4, 4)));
      host.plugins.selectTool('transform');
      // pointerDown lifts; drag the bottom-right corner from (4,4) to (8,8)
      host.plugins.pointerDown(ToolEvent(x: 4.0, y: 4.0));
      host.plugins.pointerMove(ToolEvent(x: 8.0, y: 8.0));
      host.plugins.pointerUp(ToolEvent(x: 8.0, y: 8.0));
      host.plugins.keyDown(ToolEvent(key: 'Enter'));
      expect(px(host, 6, 6), 0xFF0000FF); // scaled ~2×
      expectNoErrors(host);
    });
  });
}
