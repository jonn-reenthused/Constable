// Packs every plugin under plugins/ into app/assets/plugins/bundled.json.
// Run from the repository root: dart run tool/bundle_plugins.dart
import 'dart:io';

import 'package:constable_script/constable_script.dart';
import 'package:constable_script/plugin_io.dart';

void main() {
  final root = File(Platform.script.toFilePath()).parent.parent.path;
  final packages = loadPluginsFrom('$root/plugins', source: PluginSource.bundled)
    ..sort((a, b) => a.id.compareTo(b.id));
  final out = File('$root/app/assets/plugins/bundled.json');
  out.parent.createSync(recursive: true);
  out.writeAsStringSync(PluginPackage.encodeBundle([for (final p in packages) p.files]));
  stdout.writeln('Bundled ${packages.length} plugins: ${packages.map((p) => p.id).join(', ')}');
}
