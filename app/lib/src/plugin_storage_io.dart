import 'dart:io';

import 'package:constable_script/constable_script.dart';
import 'package:constable_script/plugin_io.dart';
import 'package:path_provider/path_provider.dart';

const supportsFolder = true;

Future<String?> pluginFolder() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/plugins');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir.path;
}

Future<List<PluginPackage>> loadFolderPlugins() async {
  final root = await pluginFolder();
  if (root == null) return const [];
  final out = <PluginPackage>[];
  for (final d in Directory(root).listSync().whereType<Directory>()) {
    if (!File('${d.path}/plugin.json').existsSync()) continue;
    try {
      out.add(loadPluginDirectory(d.path, source: PluginSource.user));
    } catch (_) {}
  }
  return out;
}

Future<void> writeFolderPlugin(PluginPackage p) async {
  final root = await pluginFolder();
  final dir = Directory('$root/${p.id}');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  for (final e in p.files.entries) {
    final f = File('${dir.path}/${e.key}');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(e.value);
  }
}

Future<void> removeFolderPlugin(String id) async {
  final root = await pluginFolder();
  final dir = Directory('$root/$id');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
}
