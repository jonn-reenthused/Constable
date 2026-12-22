import 'dart:convert';

import 'semver.dart';

/// The host API version implemented by this build.
const hostApiVersion = SemVer(1, 0, 0);

class ManifestException implements Exception {
  final String message;
  ManifestException(this.message);
  @override
  String toString() => 'Invalid plugin manifest: $message';
}

List<Map<String, Object?>> _maps(Object? v) =>
    [for (final e in (v as List? ?? const [])) (e as Map).cast<String, Object?>()];

List<String> _strings(Object? v) => [for (final e in (v as List? ?? const [])) e.toString()];

/// A contribution declared in `plugin.json`. [id] is global: a contribution
/// from a higher-priority plugin with the same id replaces the other one.
class Contribution {
  final String id;
  final String name;
  final Map<String, Object?> raw;
  Contribution(this.raw)
      : id = raw['id'] as String? ?? (throw ManifestException('contribution without id')),
        name = raw['name'] as String? ?? raw['id'] as String;
  String? get description => raw['description'] as String?;
}

class ToolContribution extends Contribution {
  ToolContribution(super.raw);
  String get icon => raw['icon'] as String? ?? 'build';
  String? get shortcut => raw['shortcut'] as String?;
  String get group => raw['group'] as String? ?? 'tools';
  String get cursor => raw['cursor'] as String? ?? 'precise';
  int get order => raw['order'] as int? ?? 100;
  List<Map<String, Object?>> get options => _maps(raw['options']);
  List<String> get layerTypes => _strings(raw['layerTypes']);
}

class CommandContribution extends Contribution {
  CommandContribution(super.raw);
  String? get menu => raw['menu'] as String?;
  String? get shortcut => raw['shortcut'] as String?;
  int get order => raw['order'] as int? ?? 100;

  /// Whether the command is disabled when no document is open. Importers
  /// and other document-creating commands set this to false.
  bool get requiresDocument => raw['requiresDocument'] as bool? ?? true;
}

class FormatContribution extends Contribution {
  FormatContribution(super.raw);
  List<String> get extensions => [for (final e in _strings(raw['extensions'])) e.toLowerCase()];
  List<Map<String, Object?>> get options => _maps(raw['options']);
  int get priority => raw['priority'] as int? ?? 0;
}

class PanelContribution extends Contribution {
  PanelContribution(super.raw);
  String get location => raw['location'] as String? ?? 'right';
  String get icon => raw['icon'] as String? ?? 'widgets';
}

class PluginManifest {
  final String id;
  final String name;
  final String version;
  final String apiVersion;
  final String main;
  final String? description;
  final String? author;
  final Map<String, String> dependencies;
  final List<ToolContribution> tools;
  final List<CommandContribution> commands;
  final List<FormatContribution> importers;
  final List<FormatContribution> exporters;
  final List<PanelContribution> panels;
  final List<Map<String, Object?>> settings;
  final Map<String, Object?> raw;

  PluginManifest._(this.raw)
      : id = raw['id'] as String,
        name = raw['name'] as String? ?? raw['id'] as String,
        version = raw['version'] as String? ?? '0.0.0',
        apiVersion = raw['apiVersion'] as String? ?? '^1.0.0',
        main = raw['main'] as String? ?? 'main.lua',
        description = raw['description'] as String?,
        author = raw['author'] as String?,
        dependencies = (raw['dependencies'] as Map? ?? const {})
            .map((k, v) => MapEntry(k.toString(), v.toString())),
        tools = [for (final m in _maps(_c(raw)['tools'])) ToolContribution(m)],
        commands = [for (final m in _maps(_c(raw)['commands'])) CommandContribution(m)],
        importers = [for (final m in _maps(_c(raw)['importers'])) FormatContribution(m)],
        exporters = [for (final m in _maps(_c(raw)['exporters'])) FormatContribution(m)],
        panels = [for (final m in _maps(_c(raw)['panels'])) PanelContribution(m)],
        settings = _maps(_c(raw)['settings']);

  static Map<String, Object?> _c(Map<String, Object?> raw) =>
      (raw['contributes'] as Map? ?? const {}).cast<String, Object?>();

  factory PluginManifest.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String || !RegExp(r'^[a-z0-9][a-z0-9._-]*$').hasMatch(id)) {
      throw ManifestException('"id" must be a lowercase identifier (got $id)');
    }
    final v = json['version'];
    if (v != null && SemVer.tryParse(v.toString()) == null) {
      throw ManifestException('"version" is not a semantic version');
    }
    try {
      return PluginManifest._(json);
    } on ManifestException {
      rethrow;
    } catch (e) {
      throw ManifestException(e.toString());
    }
  }

  factory PluginManifest.parse(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException catch (e) {
      throw ManifestException('plugin.json is not valid JSON: ${e.message}');
    }
    if (json is! Map) throw ManifestException('plugin.json must be an object');
    return PluginManifest.fromJson(json.cast<String, Object?>());
  }

  SemVer get semver => SemVer.tryParse(version) ?? const SemVer(0, 0, 0);

  bool get isCompatible => hostApiVersion.satisfies(apiVersion);
}
