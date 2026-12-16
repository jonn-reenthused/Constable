import 'package:constable_core/constable_core.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

void main() {
  group('filters', () {
    test('invert preserves alpha and is undoable', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(1, 1, 0xFF336699);
      doc.img.set(2, 2, 0x80FF0000);
      expect(host.plugins.runCommand('filter.invert'), isTrue);
      expect(px(host, 1, 1), 0xFFCC9966);
      expect(px(host, 2, 2), 0x8000FFFF);
      expect(px(host, 0, 0), 0x00FFFFFF); // transparent stays transparent
      doc.history.undo();
      expect(px(host, 1, 1), 0xFF336699);
      expectNoErrors(host);
    });

    test('invert is clipped to the selection', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          doc.img.set(x, y, 0xFF000000);
        }
      }
      doc.setSelection(Mask(4, 4)..fillRect(IRect.ltwh(1, 1, 2, 2)));
      host.plugins.runCommand('filter.invert');
      expect(px(host, 1, 1), 0xFFFFFFFF);
      expect(px(host, 2, 2), 0xFFFFFFFF);
      expect(px(host, 0, 0), 0xFF000000);
      expect(px(host, 3, 3), 0xFF000000);
      expectNoErrors(host);
    });

    test('desaturate and sepia', () {
      final host = bundledHost(width: 2, height: 1);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFFFF0000);
      doc.img.set(1, 0, 0xFF00FF00);
      host.plugins.runCommand('filter.desaturate');
      final c0 = px(host, 0, 0);
      expect(c0 & 0xFF, c0 >> 16 & 0xFF); // gray: r == g == b
      expect(c0 >> 16 & 0xFF, 76); // 0.299*255 rounded
      host.plugins.runCommand('filter.sepia');
      final s = px(host, 1, 0);
      expect(s >> 16 & 0xFF, greaterThan(s & 0xFF)); // sepia: r > b
      expectNoErrors(host);
    });

    test('brightness/contrast dialog', () {
      final host = bundledHost(width: 2, height: 1);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF808080);
      host.dialogResponder = (r) => {...r.values, 'brightness': 40, 'contrast': 0};
      host.plugins.runCommand('filter.brightness');
      expect(px(host, 0, 0) >> 16 & 0xFF, 128 + 102); // 40 * 2.55 = 102
      // cancelling the dialog applies nothing
      doc.img.set(0, 0, 0xFF808080);
      host.dialogResponder = (r) => null;
      host.plugins.runCommand('filter.brightness');
      expect(px(host, 0, 0), 0xFF808080);
      expectNoErrors(host);
    });

    test('threshold and posterize', () {
      final host = bundledHost(width: 2, height: 1);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF646464);
      doc.img.set(1, 0, 0xFFC8C8C8);
      host.dialogResponder = (r) => {...r.values, 'level': 150};
      host.plugins.runCommand('filter.threshold');
      expect(px(host, 0, 0), 0xFF000000);
      expect(px(host, 1, 0), 0xFFFFFFFF);
      host.dialogResponder = (r) => {...r.values, 'levels': 2};
      host.plugins.runCommand('filter.posterize');
      expect(px(host, 0, 0), 0xFF000000);
      expectNoErrors(host);
    });

    test('gaussian blur spreads a single pixel', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      doc.img.set(4, 4, 0xFFFFFFFF);
      host.dialogResponder = (r) => {...r.values, 'radius': 2};
      host.plugins.runCommand('filter.gaussian');
      expect(px(host, 4, 4) >> 24, lessThan(255));
      expect(px(host, 4, 3) >> 24, greaterThan(0));
      expect(px(host, 3, 3) >> 24, greaterThan(0));
      expect(px(host, 0, 0) >> 24, 0);
      expectNoErrors(host);
    });

    test('sharpen increases contrast at edges', () {
      final host = bundledHost(width: 4, height: 1);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF000000);
      doc.img.set(1, 0, 0xFF808080);
      doc.img.set(2, 0, 0xFF808080);
      doc.img.set(3, 0, 0xFF808080);
      host.plugins.runCommand('filter.sharpen');
      expect(px(host, 1, 0) >> 16 & 0xFF, greaterThan(128)); // overshoot at edge
      expectNoErrors(host);
    });

    test('find edges marks the boundary', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 4; x++) {
          doc.img.set(x, y, 0xFF000000);
        }
        for (var x = 4; x < 8; x++) {
          doc.img.set(x, y, 0xFFFFFFFF);
        }
      }
      host.plugins.runCommand('filter.edges');
      expect(px(host, 4, 4) & 0xFFFFFF, isNot(0)); // edge lit
      expect(px(host, 0, 0) & 0xFFFFFF, 0); // flat area dark
      expectNoErrors(host);
    });

    test('pixelate averages each block', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          doc.img.set(x, y, y < 2 ? 0xFFFF0000 : 0xFF00FF00);
        }
      }
      host.dialogResponder = (r) => {...r.values, 'size': 4};
      host.plugins.runCommand('filter.pixelate');
      final avg = px(host, 2, 2);
      expect(avg, 0xFF7F7F00);
      expectNoErrors(host);
    });

    test('all remaining filters run without errors', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          doc.img.set(x, y, 0xFF000000 | (x * 32 << 16) | (y * 32 << 8) | (x * y * 4));
        }
      }
      host.plugins.runCommand('filter.box');
      host.plugins.runCommand('filter.emboss');
      host.plugins.runCommand('filter.despeckle');
      host.dialogResponder = (r) => r.values;
      host.plugins.runCommand('filter.hueSat');
      host.plugins.runCommand('filter.motion');
      host.plugins.runCommand('filter.unsharp');
      host.plugins.runCommand('filter.noise');
      expectNoErrors(host);
    });
  });

  group('zx spectrum', () {
    Set<int> cellColors(Document doc, int cx, int cy, int layer) {
      final l = doc.layers[layer];
      final img = doc.cel(l.id, doc.activeFrame.id).image;
      final s = <int>{};
      for (var y = cy * 8; y < cy * 8 + 8 && y < doc.height; y++) {
        for (var x = cx * 8; x < cx * 8 + 8 && x < doc.width; x++) {
          final c = img.get(x, y);
          if (c >> 24 != 0) s.add(c);
        }
      }
      return s;
    }

    test('converts to at most two palette colours per 8x8 cell', () {
      final host = bundledHost(width: 16, height: 8);
      final doc = host.activeDocument!;
      // left cell: three arbitrary colours (would clash on hardware)
      doc.img.set(0, 0, 0xFFFF8000);
      doc.img.set(1, 0, 0xFF0080FF);
      doc.img.set(2, 0, 0xFF80FF80);
      // right cell: a different pair of arbitrary colours
      doc.img.set(8, 0, 0xFFAA33CC);
      doc.img.set(9, 0, 0xFF33CCAA);
      host.dialogResponder = (r) => {...r.values, 'dither': 'none'};
      host.plugins.runCommand('zx.convert');
      for (final cx in [0, 1]) {
        final colors = cellColors(doc, cx, 0, doc.activeLayerIndex);
        expect(colors.length, lessThanOrEqualTo(2), reason: 'cell $cx: $colors');
        for (final c in colors) {
          // every channel must be a Spectrum level (0, 0xCD or 0xFF)
          for (var i = 16; i >= 0; i -= 8) {
            final ch = c >> i & 0xFF;
            expect(ch == 0 || ch == 0xCD || ch == 0xFF, isTrue,
                reason: 'channel $ch in ${c.toRadixString(16)}');
          }
        }
      }
      expectNoErrors(host);
    });

    test('transparent pixels stay transparent', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFFFF0000);
      doc.img.set(1, 0, 0x40FF00FF); // below opaque threshold
      host.dialogResponder = (r) => {...r.values, 'dither': 'none'};
      host.plugins.runCommand('zx.convert');
      expect(px(host, 0, 0) >> 24, 0xFF);
      expect(px(host, 1, 0), 0);
      expect(px(host, 7, 7), 0);
      expectNoErrors(host);
    });

    test('a two-colour sprite survives conversion intact', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      // checkerboard of exact Spectrum colours
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          doc.img.set(x, y, (x + y) % 2 == 0 ? 0xFF000000 : 0xFFCDCDCD);
        }
      }
      host.dialogResponder = (r) => {...r.values, 'dither': 'none'};
      host.plugins.runCommand('zx.convert');
      expect(px(host, 0, 0), 0xFF000000);
      expect(px(host, 1, 0), 0xFFCDCDCD);
      expectNoErrors(host);
    });

    test('ordered dithering fills a mid-tone with both cell colours', () {
      final host = bundledHost(width: 8, height: 8);
      final doc = host.activeDocument!;
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          doc.img.set(x, y, 0xFF666666); // between normal black and white
        }
      }
      host.dialogResponder = (r) => {...r.values, 'dither': 'ordered'};
      host.plugins.runCommand('zx.convert');
      final colors = cellColors(doc, 0, 0, doc.activeLayerIndex);
      expect(colors.length, 2);
      expectNoErrors(host);
    });
  });

    test('levels remaps channels via input/output range and gamma', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF808080);
      doc.img.set(1, 0, 0xFF000000);
      host.dialogResponder = (r) => {...r.values, 'inBlack': 0, 'inWhite': 255, 'gamma': 100, 'outBlack': 0, 'outWhite': 255};
      host.plugins.runCommand('filter.levels');
      expect(px(host, 0, 0), 0xFF808080); // identity
      host.dialogResponder = (r) => {...r.values, 'inBlack': 128, 'inWhite': 255, 'gamma': 100, 'outBlack': 0, 'outWhite': 255};
      host.plugins.runCommand('filter.levels');
      expect(px(host, 0, 0), 0xFF000000); // 0x80 at the new black point -> 0
      expect(px(host, 1, 0), 0xFF000000);
      expectNoErrors(host);
    });

    test('curves maps channels through the five-point curve', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF808080);
      host.dialogResponder = (r) => {...r.values, 'p0': 0, 'p1': 64, 'p2': 200, 'p3': 192, 'p4': 255};
      host.plugins.runCommand('filter.curves');
      expect(px(host, 0, 0), 0xFFC8C8C8); // midpoint mapped to 200
      expectNoErrors(host);
    });

    test('color balance shifts channels independently', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF808080);
      host.dialogResponder = (r) => {...r.values, 'cr': 40, 'mg': -20, 'yb': 0};
      host.plugins.runCommand('filter.colorBalance');
      final c = px(host, 0, 0);
      expect(c >> 16 & 0xFF, 0x80 + (40 * 2.55).round());
      expect(c >> 8 & 0xFF, 0x80 - (20 * 2.55).round());
      expect(c & 0xFF, 0x80);
      expectNoErrors(host);
    });

    test('replace color swaps matching pixels within tolerance', () {
      final host = bundledHost(width: 4, height: 4);
      final doc = host.activeDocument!;
      doc.img.set(0, 0, 0xFF101010);
      doc.img.set(1, 0, 0xFF808080);
      host.dialogResponder = (r) => {...r.values, 'from': 0xFF000000, 'to': 0xFFFF0000, 'tolerance': 32};
      host.plugins.runCommand('filter.replaceColor');
      expect(px(host, 0, 0), 0xFFFF0000);
      expect(px(host, 1, 0), 0xFF808080); // out of tolerance
      expectNoErrors(host);
    });

    test('lut and map filters scale to large documents', () {
      final host = bundledHost(width: 1536, height: 1536);
      for (final id in [
        'filter.invert',
        'filter.brightness',
        'filter.levels',
        'filter.curves',
        'filter.colorBalance',
        'filter.desaturate',
        'filter.box',
      ]) {
        host.errors.clear();
        host.plugins.runCommand(id);
        expect(host.errors, isEmpty, reason: id);
      }
    });
}
