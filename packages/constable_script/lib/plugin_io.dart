/// Loading plugins from the file system (desktop and tests only).
library;

import 'dart:io';

import 'constable_script.dart';

/// Reads all text files of a plugin folder.
PluginPackage loadPluginDirectory(String path, {PluginSource source = PluginSource.user}) {
  final dir = Directory(path);
  final files = <String, String>{};
  for (final f in dir.listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(dir.path.length + 1).replaceAll('\\', '/');
    if (rel.split('/').any((s) => s.startsWith('.'))) continue;
    if (!(rel.endsWith('.lua') || rel.endsWith('.json') || rel.endsWith('.md') || rel.endsWith('.svg'))) continue;
    files[rel] = f.readAsStringSync();
  }
  return PluginPackage.fromFiles(files, source: source, location: dir.absolute.path);
}

/// Loads every plugin folder (containing plugin.json) under [root].
List<PluginPackage> loadPluginsFrom(String root, {PluginSource source = PluginSource.user}) {
  final dir = Directory(root);
  if (!dir.existsSync()) return const [];
  return [
    for (final d in dir.listSync().whereType<Directory>())
      if (File('${d.path}/plugin.json').existsSync()) loadPluginDirectory(d.path, source: source)
  ];
}
