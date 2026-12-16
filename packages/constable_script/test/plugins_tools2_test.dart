import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

void main() {
  group('retouch tools', () {
    test('clone stamp copies from the alt-clicked source', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      doc.img.set(2, 2, 0xFFFF0000);
      doc.img.set(3, 2, 0xFF00FF00);
      host.plugins.selectTool('clonestamp');
      host.plugins.pointerDown(ToolEvent(x: 2.5, y: 2.5, alt: true)); // set source
      host.plugins.pointerDown(ToolEvent(x: 10.5, y: 10.5)); // stamp
      expect(px(host, 10, 10), 0xFFFF0000);
      expect(px(host, 11, 10), 0xFF00FF00);
      host.plugins.pointerUp(ToolEvent(x: 10.5, y: 10.5));
      expectNoErrors(host);
    });

    test('smudge carries colour along the stroke', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      doc.img.set(2, 8, 0xFFFF0000);
      host.plugins.selectTool('smudge');
      host.plugins.pointerDown(ToolEvent(x: 2.5, y: 8.5));
      host.plugins.pointerMove(ToolEvent(x: 6.5, y: 8.5));
      host.plugins.pointerUp(ToolEvent(x: 6.5, y: 8.5));
      // pixels to the right of the source pick up some red
      expect(px(host, 4, 8) >> 16 & 0xFF, greaterThan(0));
      expectNoErrors(host);
    });

    test('dodge lightens, burn darkens', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      doc.img.set(4, 4, 0xFF404040);
      host.plugins.selectTool('dodgeburn');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 4.5));
      expect(px(host, 4, 4) >> 16 & 0xFF, greaterThan(0x40));
      host.plugins.pointerUp(ToolEvent(x: 4.5, y: 4.5));

      // switch option to burn via the tool options (options map is mutable state)
      host.plugins.setToolOption('dodgeburn', 'mode', 'burn');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 4.5));
      expect(px(host, 4, 4) >> 16 & 0xFF, lessThan(0x60));
      expectNoErrors(host);
    });

    test('blur smooths toward the neighbourhood average', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          doc.img.set(x, y, 0xFFFFFFFF);
        }
      }
      doc.img.set(4, 4, 0xFF000000);
      host.plugins.selectTool('blurbrush');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 4.5));
      expect(px(host, 4, 4) >> 16 & 0xFF, greaterThan(0));
      expectNoErrors(host);
    });
  });

  group('crop tool', () {
    test('drag rect then Enter resizes the canvas', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      doc.img.set(4, 4, 0xFFFF0000);
      host.plugins.selectTool('crop');
      host.plugins.pointerDown(ToolEvent(x: 4.0, y: 4.0));
      host.plugins.pointerMove(ToolEvent(x: 11.0, y: 11.0));
      host.plugins.pointerUp(ToolEvent(x: 11.0, y: 11.0));
      expect(host.plugins.keyDown(ToolEvent(key: 'Enter')), isTrue);
      expect(doc.width, 8);
      expect(doc.height, 8);
      expect(doc.img.get(0, 0), 0xFFFF0000); // red pixel moved to origin
      expectNoErrors(host);
    });

    test('Escape cancels without resizing', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      host.plugins.selectTool('crop');
      host.plugins.pointerDown(ToolEvent(x: 4.0, y: 4.0));
      host.plugins.pointerMove(ToolEvent(x: 11.0, y: 11.0));
      host.plugins.pointerUp(ToolEvent(x: 11.0, y: 11.0));
      expect(host.plugins.keyDown(ToolEvent(key: 'Escape')), isTrue);
      expect(doc.width, 16);
      expectNoErrors(host);
    });
  });

  group('symmetry', () {
    test('vertical axis mirrors painted pixels', () {
      final host = bundledHost(width: 16, height: 16);
      host.plugins.runCommand('symmetry.x');
      final doc = host.activeDocument!;
      doc.img.set(3, 5, 0xFFFF0000);
      doc.notify(const PixelsChanged());
      expect(px(host, 3, 5), 0xFFFF0000);
      expect(px(host, 12, 5), 0xFFFF0000); // mirrored across x=8
      expectNoErrors(host);
    });

    test('both axes mirror to all quadrants', () {
      final host = bundledHost(width: 16, height: 16);
      host.plugins.runCommand('symmetry.both');
      final doc = host.activeDocument!;
      doc.img.set(3, 5, 0xFF00FF00);
      doc.notify(const PixelsChanged());
      expect(px(host, 12, 5), 0xFF00FF00);
      expect(px(host, 3, 10), 0xFF00FF00);
      expect(px(host, 12, 10), 0xFF00FF00);
      expectNoErrors(host);
    });

    test('off stops mirroring', () {
      final host = bundledHost(width: 16, height: 16);
      host.plugins.runCommand('symmetry.x');
      host.plugins.runCommand('symmetry.off');
      final doc = host.activeDocument!;
      doc.img.set(3, 5, 0xFFFF0000);
      doc.notify(const PixelsChanged());
      expect(px(host, 12, 5), 0);
      expectNoErrors(host);
    });
  });

  group('quick mask', () {
    test('strokes divert to the mask and exiting applies the selection', () {
      final host = bundledHost(width: 16, height: 16);
      final doc = host.activeDocument!;
      host.plugins.runCommand('quickmask.toggle');
      // paint black (protect) at (4,4)
      doc.img.set(4, 4, 0xFF000000);
      doc.img.set(5, 4, 0xFF000000);
      doc.notify(const PixelsChanged());
      // diverted pixels restored (doc unchanged)
      expect(px(host, 4, 4), 0);
      host.plugins.runCommand('quickmask.toggle');
      final sel = doc.selection!;
      expect(sel.contains(4, 4), isFalse); // painted black = protected
      expect(sel.contains(0, 0), isTrue);
      expectNoErrors(host);
    });
  });

  group('text tool', () {
    test('creates a vector layer with glyph outline paths and text meta', () {
      final host = bundledHost(width: 64, height: 32);
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFFFF0000;
      host.dialogResponder =
          (r) => {...r.values, 'text': 'A', 'scale': 1, 'spacing': 1, 'lineSpacing': 2};
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 8.5));
      expect(doc.layers.length, 2);
      final layer = doc.layers[1];
      expect(layer.type, LayerType.vector);
      expect(layer.name, 'A');
      expect(layer.meta['text'], 'A');
      expect(layer.meta['x'], 4);
      expect(layer.meta['y'], 8);
      final cel = doc.cel(layer.id, doc.activeFrame.id);
      expect(cel.paths, isNotEmpty);
      expect(cel.paths.every((p) => p.closed && p.fillColor == 0xFFFF0000 && p.strokeColor == null),
          isTrue);
      expectNoErrors(host);
    });

    test('clicking a text layer re-edits it in place', () {
      final host = bundledHost(width: 64, height: 32);
      final doc = host.activeDocument!;
      host.dialogResponder =
          (r) => {...r.values, 'text': 'AB', 'scale': 1, 'spacing': 1, 'lineSpacing': 2};
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 8.5));
      final pathsBefore = doc.layers[1].meta['text'];
      expect(pathsBefore, 'AB');
      // second click on the text layer edits, not a new layer
      host.dialogResponder =
          (r) => {...r.values, 'text': 'CD', 'scale': 2, 'spacing': 1, 'lineSpacing': 2};
      host.plugins.pointerDown(ToolEvent(x: 40.5, y: 24.5));
      expect(doc.layers.length, 2);
      expect(doc.layers[1].meta['text'], 'CD');
      expect(doc.layers[1].meta['scale'], 2);
      expect(doc.layers[1].meta['x'], 4); // position preserved
      expect(doc.layers[1].meta['y'], 8);
      expectNoErrors(host);
    });

    test('empty text stamps nothing and cancel paints nothing', () {
      final host = bundledHost(width: 32, height: 16);
      host.dialogResponder = (r) => {...r.values, 'text': ''};
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 1.5, y: 1.5));
      host.dialogResponder = (r) => null;
      host.plugins.pointerDown(ToolEvent(x: 2.5, y: 2.5));
      expect(host.activeDocument!.layers.length, 1);
      expectNoErrors(host);
    });

    test('layer meta survives serialization', () {
      final d = Document(width: 8, height: 8);
      d.layers[0].meta['text'] = 'hi';
      d.layers[0].meta['scale'] = 2;
      final back = Layer.fromJson(d.layers[0].toJson());
      expect(back.meta['text'], 'hi');
      expect(back.meta['scale'], 2);
    });
  });

  group('history panel support', () {
    test('jumpTo walks the undo/redo stacks', () {
      final d = Document(width: 4, height: 4);
      d.history.transaction('a', () => d.activeCel!.image.set(0, 0, 1));
      d.history.transaction('b', () => d.activeCel!.image.set(1, 0, 2));
      d.history.transaction('c', () => d.activeCel!.image.set(2, 0, 3));
      expect(d.history.entryNames, ['a', 'b', 'c']);
      d.history.jumpTo(1);
      expect(d.img.get(2, 0), 0);
      expect(d.img.get(0, 0), 1);
      expect(d.history.redoNames, ['b', 'c']);
      d.history.jumpTo(3);
      expect(d.img.get(2, 0), 3);
    });
  });
}
