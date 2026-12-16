import 'dart:typed_data';

import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

void main() {
  test('all bundled plugins activate', () {
    final host = bundledHost();
    for (final p in host.plugins.packages) {
      expect(host.plugins.state(p.id), PluginState.active, reason: '${p.id}: ${host.plugins.error(p.id)}');
    }
    expectNoErrors(host);
  });

  group('brush', () {
    test('draws a pixel-perfect line and undoes in one step', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFFFF0000;
      host.plugins.selectTool('brush');
      host.drag([(0, 0), (1, 0), (1, 1), (2, 1), (5, 1)]);
      expectNoErrors(host);
      expect(px(host, 0, 0), 0xFFFF0000);
      expect(px(host, 1, 0), 0, reason: 'L corner removed');
      expect(px(host, 1, 1), 0xFFFF0000);
      expect(px(host, 5, 1), 0xFFFF0000);
      doc.history.undo();
      expect(doc.img.isEmpty, isTrue);
    });

    test('size and shape, secondary colour, selection clipping', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.secondaryColor = 0xFF00FF00;
      host.plugins.setToolOption('brush', 'size', 3);
      host.plugins.selectTool('brush');
      doc.setSelection(Mask(16, 16)..fillRect(const IRect(0, 0, 5, 16)));
      host.click(4, 4, button: 'secondary');
      expectNoErrors(host);
      expect(px(host, 3, 3), 0xFF00FF00);
      expect(px(host, 4, 5), 0xFF00FF00);
      expect(px(host, 5, 4), 0, reason: 'outside selection');
    });

    test('opacity does not accumulate within a stroke', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.primaryColor = 0xFF000000;
      host.plugins.setToolOption('brush', 'opacity', 50);
      host.plugins.setToolOption('brush', 'pixelPerfect', false);
      host.plugins.selectTool('brush');
      host.drag([(2, 2), (6, 2), (2, 2)]);
      expect(Rgba.a(px(host, 3, 2)), closeTo(128, 1));
    });

    test('eraser clears and locked layers are refused', () {
      final host = bundledHost();
      final doc = host.activeDocument!;
      doc.img.set(3, 3, 0xFFFFFFFF);
      host.plugins.selectTool('eraser');
      host.click(3, 3);
      expect(px(host, 3, 3), 0);
      doc.img.set(3, 3, 0xFFFFFFFF);
      doc.updateLayer(0, (l) => l.locked = true);
      host.click(3, 3);
      expect(px(host, 3, 3), 0xFFFFFFFF);
      expect(host.notifications.last, contains('locked'));
    });
  });

  group('fill', () {
    test('contiguous fill with tolerance', () {
      final host = bundledHost(width: 4, height: 1);
      final doc = host.activeDocument!;
      doc.img
        ..set(1, 0, 0xFF000000)
        ..set(3, 0, 0xFF000000);
      doc.primaryColor = 0xFF0000FF;
      host.plugins.selectTool('fill');
      host.click(0, 0);
      expectNoErrors(host);
      expect(px(host, 0, 0), 0xFF0000FF);
      expect(px(host, 2, 0), 0);
      host.plugins.setToolOption('fill', 'contiguous', false);
      host.click(2, 0);
      expect(px(host, 2, 0), 0xFF0000FF);
    });
  });

  group('images', () {
    test('png round trip through importer and exporter', () {
      final host = bundledHost(width: 3, height: 2);
      final doc = host.activeDocument!;
      doc.img.set(1, 1, 0xFF112233);
      final bytes = host.plugins.exportDocument(doc, 'export.png', {'scale': 2});
      final back = host.plugins.importFile(bytes, 'pic.png');
      expect(back.width, 6);
      expect(back.activeCel!.image.get(2, 2), 0xFF112233);
      expect(back.activeCel!.image.get(3, 3), 0xFF112233);
      expect(back.history.canUndo, isFalse);
    });

    test('animated gif keeps frames and durations', () {
      final host = bundledHost(width: 2, height: 2);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFFFF0000);
      doc.addFrame();
      doc.activeCel!.image.set(1, 1, 0xFF00FF00);
      doc.setFrameDuration(1, 250);
      final gif = host.plugins.exportDocument(doc, 'export.gif', host.plugins.exporterDefaults('export.gif'));
      final back = host.plugins.importFile(gif, 'anim.gif');
      expect(back.frames.length, 2);
      expect(back.frames[1].duration, 250);
      expect(back.cel(back.layers[0].id, back.frames[1].id).image.get(1, 1), 0xFF00FF00);
      expectNoErrors(host);
    });

    test('bad data reports an error', () {
      final host = bundledHost();
      expect(() => host.plugins.importFile(Uint8List.fromList([1, 2, 3]), 'x.png'), throwsA(isA<ScriptError>()));
    });
  });
}
