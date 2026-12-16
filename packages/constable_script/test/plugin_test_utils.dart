import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:constable_script/plugin_io.dart';
import 'package:constable_script/testing.dart';
import 'package:test/test.dart';

const pluginsRoot = '../../plugins';

/// A host with every bundled plugin loaded and a fresh document.
HeadlessHost bundledHost({int width = 16, int height = 16}) {
  final host = HeadlessHost();
  for (final p in loadPluginsFrom(pluginsRoot, source: PluginSource.bundled)) {
    host.plugins.addPackage(p);
  }
  host.plugins.reloadAll();
  host.newDocument(width, height);
  return host;
}

void expectNoErrors(HeadlessHost host) => expect(host.errors, isEmpty);

int px(HeadlessHost host, int x, int y, {int? layer}) {
  final d = host.activeDocument!;
  final l = d.layers[layer ?? d.activeLayerIndex];
  return d.cel(l.id, d.activeFrame.id).image.get(x, y);
}

extension DocX on Document {
  TiledImage get img => activeCel!.image;
}
