import 'dart:convert';
import 'dart:typed_data';

import 'package:constable_script/constable_script.dart';

import 'plugin_storage_stub.dart' if (dart.library.io) 'plugin_storage_io.dart' as platform;
import 'settings_store.dart';

/// Stores user-installed plugins: a folder on desktop, preferences on web.
class PluginStorage {
  final SettingsStore settings;
  PluginStorage(this.settings);

  bool get hasFolder => platform.supportsFolder;

  Future<String?> folder() => platform.pluginFolder();

  Future<List<PluginPackage>> loadUserPlugins() async {
    final out = <PluginPackage>[];
    if (platform.supportsFolder) {
      out.addAll(await platform.loadFolderPlugins());
    } else {
      final stored = (jsonDecode(settings.getString('user-plugins') ?? '{}') as Map).cast<String, String>();
      for (final zip in stored.values) {
        try {
          out.add(PluginPackage.fromZip(base64Decode(zip)));
        } catch (_) {}
      }
    }
    return out;
  }

  /// Installs a plugin zip and returns its package.
  Future<PluginPackage> install(Uint8List zip) async {
    final p = PluginPackage.fromZip(zip);
    if (platform.supportsFolder) {
      await platform.writeFolderPlugin(p);
    } else {
      final stored = (jsonDecode(settings.getString('user-plugins') ?? '{}') as Map).cast<String, String>();
      stored[p.id] = base64Encode(zip);
      settings.setString('user-plugins', jsonEncode(stored));
    }
    return p;
  }

  Future<void> uninstall(String id) async {
    if (platform.supportsFolder) {
      await platform.removeFolderPlugin(id);
    } else {
      final stored = (jsonDecode(settings.getString('user-plugins') ?? '{}') as Map).cast<String, String>();
      stored.remove(id);
      settings.setString('user-plugins', jsonEncode(stored));
    }
  }
}
