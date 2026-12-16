import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'manifest.dart';

/// Where a plugin came from. Later sources override earlier ones.
enum PluginSource { bundled, user, development }

/// A plugin's manifest and source files, independent of where it was loaded.
class PluginPackage {
  final PluginManifest manifest;
  final Map<String, String> files;
  final PluginSource source;
  final String? location;

  PluginPackage(this.manifest, this.files, {this.source = PluginSource.bundled, this.location});

  String get id => manifest.id;

  factory PluginPackage.fromFiles(Map<String, String> files,
      {PluginSource source = PluginSource.bundled, String? location}) {
    final m = files['plugin.json'];
    if (m == null) throw ManifestException('missing plugin.json');
    final manifest = PluginManifest.parse(m);
    if (!files.containsKey(manifest.main)) {
      throw ManifestException('main file "${manifest.main}" not found');
    }
    return PluginPackage(manifest, files, source: source, location: location);
  }

  /// Loads a plugin from a zip. Files may sit at the root or in one folder.
  factory PluginPackage.fromZip(Uint8List bytes, {PluginSource source = PluginSource.user, String? location}) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, String>{};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      files[f.name.replaceAll('\\', '/')] = utf8.decode(f.content, allowMalformed: true);
    }
    var prefix = '';
    if (!files.containsKey('plugin.json')) {
      final m = files.keys.firstWhere((k) => k.endsWith('/plugin.json'),
          orElse: () => throw ManifestException('zip does not contain plugin.json'));
      prefix = m.substring(0, m.length - 'plugin.json'.length);
    }
    return PluginPackage.fromFiles({
      for (final e in files.entries)
        if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value
    }, source: source, location: location);
  }

  Uint8List toZip() {
    final archive = Archive();
    files.forEach((name, content) {
      final b = utf8.encode(content);
      archive.addFile(ArchiveFile(name, b.length, b));
    });
    return ZipEncoder().encodeBytes(archive);
  }

  /// Returns the source of a module given a Lua `require` name.
  String? module(String name) {
    final path = name.replaceAll('.', '/');
    return files['$path.lua'] ?? files['$path/init.lua'];
  }

  /// Serialises many packages into one JSON bundle (used for bundled assets).
  static String encodeBundle(List<Map<String, String>> plugins) => jsonEncode(plugins);

  static List<PluginPackage> decodeBundle(String json, {PluginSource source = PluginSource.bundled}) => [
        for (final p in (jsonDecode(json) as List))
          PluginPackage.fromFiles((p as Map).cast<String, String>(), source: source)
      ];
}
