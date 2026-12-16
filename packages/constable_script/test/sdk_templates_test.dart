import 'dart:typed_data';

import 'package:constable_script/plugin_io.dart';
import 'package:constable_script/testing.dart';
import 'package:test/test.dart';

import 'plugin_test_utils.dart';

/// The SDK templates must stay in sync with the host API.
void main() {
  HeadlessHost hostWith(String template) {
    final host = HeadlessHost();
    host.plugins.addPackage(loadPluginDirectory('../../sdk/templates/$template'));
    host.plugins.reloadAll();
    host.newDocument(16, 16);
    return host;
  }

  test('tool template registers and paints', () {
    final host = hostWith('tool');
    expectNoErrors(host);
    expect(host.plugins.tools.map((t) => t.id), contains('mytool'));
    host.plugins.selectTool('mytool');
    host.drag([(2, 2), (4, 4)]);
    expectNoErrors(host);
    expect(px(host, 3, 3), isNot(0));
  });

  test('format template exports and re-imports', () {
    final host = hostWith('format');
    expect(host.plugins.importers.map((i) => i.id), contains('raw'));
    final doc = host.activeDocument!;
    doc.activeCel!.image.set(1, 1, 0xFFFF0000);
    final bytes = host.plugins.exportDocument(doc, 'raw', {'allFrames': false});
    final back = host.plugins.importFile(Uint8List.fromList(bytes), 'x.raw');
    expect(back.width, 16);
    expect(back.cel(back.layers[0].id, back.frames[0].id).image.get(1, 1), 0xFFFF0000);
    expectNoErrors(host);
  });

  test('panel template builds fields', () {
    final host = hostWith('panel');
    expect(host.plugins.panels.map((p) => p.id), contains('docinfo'));
    final fields = host.plugins.buildPanel('docinfo');
    expect(fields.any((f) => f['id'] == 'size'), isTrue);
    expectNoErrors(host);
  });
}
