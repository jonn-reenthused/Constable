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
    test('commits a text layer whose spec renders in the composite', () {
      final host = bundledHost(width: 64, height: 32);
      final doc = host.activeDocument!;
      host.richTextResponder = (r) => {
            'x': r.x,
            'y': r.y,
            'runs': [
              {'text': 'A', 'size': 8, 'bold': false, 'italic': false, 'color': 0xFFFF0000},
            ],
          };
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 8.5));
      expect(doc.layers.length, 2);
      final layer = doc.layers[1];
      expect(layer.type, LayerType.text);
      expect(layer.name, 'A');
      final cel = doc.cel(layer.id, doc.activeFrame.id);
      expect(cel.text, isNotNull);
      expect(cel.text!.x, 4);
      expect(cel.text!.y, 8);
      expect(cel.text!.runs.first.text, 'A');
      // the composite renders the spec via the fallback rasterizer
      final comp = doc.composite();
      var painted = 0;
      for (final c in comp.data) {
        if (c >>> 24 != 0) painted++;
      }
      expect(painted, greaterThan(0));
      expectNoErrors(host);
    });

    test('the edit request hides the source layer and prefills its runs', () {
      final host = bundledHost(width: 64, height: 32);
      final doc = host.activeDocument!;
      host.richTextResponder =
          (r) => {'x': r.x, 'y': r.y, 'runs': [{'text': 'AB', 'size': 8, 'color': 0xFFFFFFFF}]};
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 4.5, y: 8.5));
      // second click on the text layer: edit request carries the layer index
      // and its stored runs
      TextEditRequest? seen;
      host.richTextResponder = (r) {
        seen = r;
        return {'x': r.x, 'y': r.y + 4, 'runs': r.runs};
      };
      host.plugins.pointerDown(ToolEvent(x: 40.5, y: 24.5));
      expect(seen!.layerIndex, 1);
      expect(seen!.runs.first['text'], 'AB');
      expect(doc.layers.length, 2); // edited in place, no new layer
      expect(doc.cel(doc.layers[1].id, doc.activeFrame.id).text!.y, 12); // moved
      expectNoErrors(host);
    });

    test('cancel and empty text leave the document untouched', () {
      final host = bundledHost(width: 32, height: 16);
      host.richTextResponder = (r) => {
            'x': r.x,
            'y': r.y,
            'runs': [
              {'text': ''}
            ],
          };
      host.plugins.selectTool('text');
      host.plugins.pointerDown(ToolEvent(x: 1.5, y: 1.5));
      host.richTextResponder = (r) => null;
      host.plugins.pointerDown(ToolEvent(x: 2.5, y: 2.5));
      expect(host.activeDocument!.layers.length, 1);
      expectNoErrors(host);
    });

    test('text specs serialize with the cel', () {
      final d = Document(width: 8, height: 8);
      final cel = d.cel(d.layers[0].id, d.frames[0].id);
      cel.text = TextSpec(x: 2, y: 3, runs: [
        TextSpanSpec('hi', size: 12, bold: true, color: 0xFF00FF00),
      ]);
      final clone = cel.clone();
      expect(clone.text!.x, 2);
      expect(clone.text!.runs.first.bold, isTrue);
      expect(clone.text!.runs.first.color, 0xFF00FF00);
      // json round trip
      final back = TextSpec.fromJson(cel.text!.toJson());
      expect(back.plainText, 'hi');
      expect(back.runs.first.size, 12);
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
