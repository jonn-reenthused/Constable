import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Synchronous JSON settings backed by SharedPreferences (loaded at start).
class SettingsStore {
  final SharedPreferences _prefs;
  SettingsStore._(this._prefs);

  static Future<SettingsStore> load() async => SettingsStore._(await SharedPreferences.getInstance());

  Map<String, Object?> read(String namespace) {
    final raw = _prefs.getString('ns:$namespace');
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  void write(String namespace, Map<String, Object?> values) =>
      _prefs.setString('ns:$namespace', jsonEncode(values));

  String? getString(String key) => _prefs.getString(key);
  void setString(String key, String value) => _prefs.setString(key, value);
  void remove(String key) => _prefs.remove(key);
}
