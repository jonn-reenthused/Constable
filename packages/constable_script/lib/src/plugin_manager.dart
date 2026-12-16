import 'dart:typed_data';

import 'package:constable_core/constable_core.dart';

import 'host_api.dart';
import 'host_context.dart';
import 'lua_runtime.dart';
import 'manifest.dart';
import 'overlay.dart';
import 'plugin_package.dart';
import 'script_value.dart';

enum PluginState { disabled, active, failed, incompatible, overridden }

class LogEntry {
  final DateTime time;
  final String pluginId;
  final String level;
  final String message;
  LogEntry(this.pluginId, this.level, this.message) : time = DateTime.now();
  @override
  String toString() => '[$level] $pluginId: $message';
}

/// Pointer/keyboard event delivered to the active tool.
class ToolEvent {
  final double x, y;
  final String button;
  final double pressure;
  final bool shift, ctrl, alt, meta;
  final String? key;
  const ToolEvent({
    this.x = 0,
    this.y = 0,
    this.button = 'primary',
    this.pressure = 1,
    this.shift = false,
    this.ctrl = false,
    this.alt = false,
    this.meta = false,
    this.key,
  });
}

/// A running plugin.
class PluginInstance {
  final PluginPackage package;
  final LuaRuntime runtime;
  final Map<String, Map<String, ScriptFunction>> toolHandlers = {};
  final Map<String, ScriptFunction> commands = {};
  final Map<String, ScriptFunction> importers = {};
  final Map<String, ScriptFunction> exporters = {};
  final Map<String, Map<String, ScriptFunction>> panels = {};
  final Map<String, ScriptFunction> snapProviders = {};
  final Set<String> blendModes = {};
  final Map<String, List<ScriptFunction>> eventHandlers = {};
  final Map<int, HostTimer> timers = {};
  ScriptFunction? deactivate;
  Map<String, Object?> settings = {};

  PluginInstance(this.package, this.runtime);
  String get id => package.id;
  PluginManifest get manifest => package.manifest;
}

class _Effective<T extends Contribution> {
  final T contribution;
  final String pluginId;
  _Effective(this.contribution, this.pluginId);
}

class ToolInfo {
  final ToolContribution meta;
  final String pluginId;
  ToolInfo(this.meta, this.pluginId);
  String get id => meta.id;
}

class CommandInfo {
  final CommandContribution meta;
  final String pluginId;
  CommandInfo(this.meta, this.pluginId);
  String get id => meta.id;
}

class FormatInfo {
  final FormatContribution meta;
  final String pluginId;
  FormatInfo(this.meta, this.pluginId);
  String get id => meta.id;
}

class PanelInfo {
  final PanelContribution meta;
  final String pluginId;
  PanelInfo(this.meta, this.pluginId);
  String get id => meta.id;
}

class ClipboardData {
  final PixelBuffer image;
  final int x, y;
  ClipboardData(this.image, this.x, this.y);
}

/// Loads plugins, resolves overrides and dispatches host events to them.
class PluginManager {
  final HostContext host;
  final Map<String, Map<PluginSource, PluginPackage>> _packages = {};
  final Map<String, PluginInstance> _instances = {};
  final Map<String, PluginState> _states = {};
  final Map<String, String> _errors = {};
  final Set<String> _disabled = {};
  final List<LogEntry> logs = [];
  final List<void Function()> _listeners = [];

  final Map<String, _Effective<ToolContribution>> _tools = {};
  final Map<String, _Effective<CommandContribution>> _commands = {};
  final Map<String, _Effective<FormatContribution>> _importers = {};
  final Map<String, _Effective<FormatContribution>> _exporters = {};
  final Map<String, _Effective<PanelContribution>> _panels = {};
  final Map<String, Map<String, Object?>> _toolOptions = {};
  final Map<String, List<OverlayItem>> _overlays = {};
  final Map<String, int> panelRevisions = {};

  String? _activeToolId;
  bool snapEnabled = false;
  ClipboardData? clipboard;
  int _timerIds = 0;
  int overlayRevision = 0;
  Document? _observedDoc;

  /// Transactions opened with `history.begin` per document.
  final Map<Document, String> openTransactions = {};

  PluginManager(this.host) {
    final s = host.loadSettings('plugins');
    _disabled.addAll((s['disabled'] as List? ?? const []).cast<String>());
    snapEnabled = s['snap'] as bool? ?? false;
    final opts = host.loadSettings('tool-options');
    opts.forEach((k, v) => _toolOptions[k] = (v as Map).cast<String, Object?>());
  }

  // ---- listeners ----
  void addListener(void Function() l) => _listeners.add(l);
  void removeListener(void Function() l) => _listeners.remove(l);
  void changed() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  // ---- packages ----
  void addPackage(PluginPackage p) {
    _packages.putIfAbsent(p.id, () => {})[p.source] = p;
  }

  void removePackage(String id, PluginSource source) {
    _packages[id]?.remove(source);
    if (_packages[id]?.isEmpty ?? false) _packages.remove(id);
  }

  /// The highest-priority package for each plugin id.
  List<PluginPackage> get packages => [
        for (final m in _packages.values)
          m[PluginSource.values.lastWhere((s) => m.containsKey(s))]!
      ];

  List<PluginPackage> allPackages(String id) => _packages[id]?.values.toList() ?? const [];

  PluginPackage? package(String id) {
    final m = _packages[id];
    if (m == null || m.isEmpty) return null;
    return m[PluginSource.values.lastWhere((s) => m.containsKey(s))];
  }

  PluginState state(String id) => _states[id] ?? PluginState.disabled;
  String? error(String id) => _errors[id];
  bool isEnabled(String id) => !_disabled.contains(id);
  PluginInstance? instance(String id) => _instances[id];

  void setEnabled(String id, bool enabled) {
    enabled ? _disabled.remove(id) : _disabled.add(id);
    _saveState();
    reloadAll();
  }

  void _saveState() => host.saveSettings('plugins', {'disabled': _disabled.toList(), 'snap': snapEnabled});

  void setSnapEnabled(bool v) {
    snapEnabled = v;
    _saveState();
    changed();
  }

  // ---- lifecycle ----

  /// (Re)loads every enabled plugin. Packages are activated bundled first so
  /// user plugins override contributions with the same id.
  void reloadAll() {
    final prevTool = _activeToolId;
    for (final id in _instances.keys.toList()) {
      _unload(id);
    }
    _states.clear();
    _errors.clear();
    _resolveContributions();
    final order = packages.toList()
      ..sort((a, b) => a.source.index != b.source.index
          ? a.source.index - b.source.index
          : a.id.compareTo(b.id));
    final loaded = <String>{};
    void load(PluginPackage p, Set<String> stack) {
      if (loaded.contains(p.id) || state(p.id) != PluginState.disabled) return;
      if (!isEnabled(p.id)) return;
      if (!p.manifest.isCompatible) {
        _states[p.id] = PluginState.incompatible;
        _errors[p.id] = 'requires host API ${p.manifest.apiVersion}, host is $hostApiVersion';
        return;
      }
      for (final dep in p.manifest.dependencies.entries) {
        final d = package(dep.key);
        if (d == null || !d.manifest.semver.satisfies(dep.value) || !isEnabled(dep.key)) {
          _states[p.id] = PluginState.failed;
          _errors[p.id] = 'missing dependency ${dep.key} ${dep.value}';
          return;
        }
        if (stack.contains(dep.key)) continue;
        load(d, {...stack, p.id});
      }
      loaded.add(p.id);
      _activate(p);
    }

    for (final p in order) {
      load(p, {});
    }
    _activeToolId = prevTool != null && _tools.containsKey(prevTool) && _toolReady(prevTool)
        ? prevTool
        : null;
    _activeToolId ??= tools.where((t) => _toolReady(t.id)).firstOrNull?.id;
    overlayRevision++;
    changed();
  }

  /// Reloads a single plugin (hot reload).
  void reload(String id) => reloadAll();

  void _resolveContributions() {
    _tools.clear();
    _commands.clear();
    _importers.clear();
    _exporters.clear();
    _panels.clear();
    final order = packages.where((p) => isEnabled(p.id) && p.manifest.isCompatible).toList()
      ..sort((a, b) => a.source.index != b.source.index
          ? a.source.index - b.source.index
          : a.id.compareTo(b.id));
    for (final p in order) {
      final m = p.manifest;
      for (final c in m.tools) {
        _tools[c.id] = _Effective(c, p.id);
      }
      for (final c in m.commands) {
        _commands[c.id] = _Effective(c, p.id);
      }
      for (final c in m.importers) {
        _importers[c.id] = _Effective(c, p.id);
      }
      for (final c in m.exporters) {
        _exporters[c.id] = _Effective(c, p.id);
      }
      for (final c in m.panels) {
        _panels[c.id] = _Effective(c, p.id);
      }
    }
  }

  /// Plugin ids whose contribution [id] of any kind is overridden by another.
  String? overriddenBy(String pluginId, String contributionId) {
    for (final map in [_tools, _commands, _importers, _exporters, _panels]) {
      final e = map[contributionId];
      if (e != null && e.pluginId != pluginId) return e.pluginId;
    }
    return null;
  }

  void _activate(PluginPackage p) {
    final rt = LuaRuntime(p.id);
    final inst = PluginInstance(p, rt);
    inst.settings = host.loadSettings('plugin:${p.id}');
    rt.moduleLoader = p.module;
    rt.onPrint = (msg) => log(p.id, 'info', msg);
    _instances[p.id] = inst;
    try {
      HostApi(this, inst).install();
      final src = p.files[p.manifest.main]!;
      final result = rt.exec(src, chunkName: '@${p.id}/${p.manifest.main}');
      final module = result.isEmpty ? null : result.first;
      if (module is Map) {
        final act = module['activate'];
        final deact = module['deactivate'];
        if (deact is ScriptFunction) inst.deactivate = retain(deact);
        if (act is ScriptFunction) act.call();
      }
      _states[p.id] = PluginState.active;
    } catch (e) {
      _states[p.id] = PluginState.failed;
      _errors[p.id] = e.toString();
      log(p.id, 'error', 'activation failed: $e');
      _unload(p.id, callDeactivate: false);
      _states[p.id] = PluginState.failed;
    }
  }

  void _unload(String id, {bool callDeactivate = true}) {
    final inst = _instances.remove(id);
    if (inst == null) return;
    if (callDeactivate && inst.deactivate != null) {
      _guard(inst, 'deactivate', () => inst.deactivate!.call());
    }
    for (final t in inst.timers.values) {
      t.cancel();
    }
    _overlays.removeWhere((k, _) => k.startsWith('$id:'));
    for (final m in inst.blendModes) {
      BlendModes.unregister(m);
    }
    inst.runtime.dispose();
  }

  void dispose() {
    for (final id in _instances.keys.toList()) {
      _unload(id);
    }
  }

  /// Runs [f] for [inst], reporting script errors instead of throwing.
  T? _guard<T>(PluginInstance inst, String what, T Function() f) {
    try {
      return f();
    } catch (e) {
      final msg = e is ScriptError ? e.message : e.toString();
      log(inst.id, 'error', '$what: $msg');
      _errors[inst.id] = msg;
      for (final d in openTransactions.keys.toList()) {
        if (openTransactions[d] == inst.id) {
          openTransactions.remove(d);
          d.history.abort();
        }
      }
      host.notify('${inst.manifest.name}: $msg', level: 'error');
      changed();
      return null;
    }
  }

  void log(String pluginId, String level, String message) {
    logs.add(LogEntry(pluginId, level, message));
    if (logs.length > 500) logs.removeRange(0, logs.length - 500);
  }

  // ---- tools ----
  List<ToolInfo> get tools {
    final list = [for (final e in _tools.values) ToolInfo(e.contribution, e.pluginId)];
    list.sort((a, b) => a.meta.group != b.meta.group
        ? a.meta.group.compareTo(b.meta.group)
        : a.meta.order - b.meta.order);
    return list;
  }

  ToolInfo? tool(String id) {
    final e = _tools[id];
    return e == null ? null : ToolInfo(e.contribution, e.pluginId);
  }

  bool _toolReady(String id) {
    final e = _tools[id];
    return e != null && _instances[e.pluginId]?.toolHandlers.containsKey(id) == true;
  }

  String? get activeToolId => _activeToolId;
  ToolInfo? get activeTool => _activeToolId == null ? null : tool(_activeToolId!);

  Map<String, ScriptFunction>? _handlers(String toolId) {
    final e = _tools[toolId];
    if (e == null) return null;
    return _instances[e.pluginId]?.toolHandlers[toolId];
  }

  void selectTool(String id) {
    if (id == _activeToolId || !_tools.containsKey(id)) return;
    final prev = _activeToolId;
    if (prev != null) _callTool(prev, 'onDeactivate', const []);
    _commitOpen();
    _activeToolId = id;
    _callTool(id, 'onActivate', [toolOptions(id)]);
    changed();
  }

  void commitOpenTransactions() => _commitOpen();

  void _commitOpen() {
    for (final d in openTransactions.keys.toList()) {
      openTransactions.remove(d);
      d.history.commit();
    }
  }

  Map<String, Object?> toolOptions(String toolId) {
    final meta = _tools[toolId]?.contribution;
    final values = <String, Object?>{};
    void collect(List<Map<String, Object?>> fields) {
      for (final f in fields) {
        final id = f['id'] as String?;
        if (id != null && f.containsKey('default')) values[id] = f['default'];
        if (f['children'] is List) collect([for (final c in f['children'] as List) (c as Map).cast()]);
      }
    }

    if (meta != null) collect(meta.options);
    values.addAll(_toolOptions[toolId] ?? const {});
    return values;
  }

  void setToolOption(String toolId, String key, Object? value) {
    (_toolOptions[toolId] ??= {})[key] = value;
    host.saveSettings('tool-options', _toolOptions);
    _callTool(toolId, 'onOptionsChanged', [toolOptions(toolId)]);
    changed();
  }

  Object? _callTool(String toolId, String handler, List<Object?> args) {
    final h = _handlers(toolId)?[handler];
    if (h == null) return null;
    final inst = _instances[_tools[toolId]!.pluginId]!;
    return _guard<Object?>(inst, '$toolId.$handler', () => h.call(args));
  }

  Map<String, Object?> _eventTable(ToolEvent e, String toolId) {
    final doc = host.activeDocument;
    final secondary = e.button == 'secondary';
    return {
      'x': e.x.floor(),
      'y': e.y.floor(),
      'fx': e.x,
      'fy': e.y,
      'button': e.button,
      'pressure': e.pressure,
      'shift': e.shift,
      'ctrl': e.ctrl,
      'alt': e.alt,
      'meta': e.meta,
      'key': e.key,
      'color': doc == null ? 0 : (secondary ? doc.secondaryColor : doc.primaryColor),
      'options': toolOptions(toolId),
    };
  }

  void _dispatch(String handler, ToolEvent e) {
    final id = _activeToolId;
    if (id == null || host.activeDocument == null) return;
    _callTool(id, handler, [_eventTable(e, id)]);
    host.requestRepaint();
  }

  void pointerDown(ToolEvent e) => _dispatch('onPointerDown', e);
  void pointerMove(ToolEvent e) => _dispatch('onPointerMove', e);
  void hover(ToolEvent e) => _dispatch('onHover', e);
  void pointerUp(ToolEvent e) {
    _dispatch('onPointerUp', e);
    final doc = host.activeDocument;
    if (doc != null && openTransactions.containsKey(doc)) {
      openTransactions.remove(doc);
      doc.history.commit();
    }
  }

  /// Returns true when the tool handled the key.
  bool keyDown(ToolEvent e) {
    final id = _activeToolId;
    if (id == null || host.activeDocument == null) return false;
    final r = _callTool(id, 'onKey', [_eventTable(e, id)]);
    host.requestRepaint();
    return r == true;
  }

  void cancelTool() {
    final id = _activeToolId;
    if (id != null) _callTool(id, 'onCancel', const []);
    final doc = host.activeDocument;
    if (doc != null && openTransactions.containsKey(doc)) {
      openTransactions.remove(doc);
      doc.history.abort();
    }
    host.requestRepaint();
  }

  // ---- commands ----
  List<CommandInfo> get commands {
    final l = [for (final e in _commands.values) CommandInfo(e.contribution, e.pluginId)];
    l.sort((a, b) => a.meta.order - b.meta.order);
    return l;
  }

  bool runCommand(String id, [List<Object?> args = const []]) {
    final e = _commands[id];
    if (e == null) return false;
    final inst = _instances[e.pluginId];
    final f = inst?.commands[id];
    if (inst == null || f == null) return false;
    _guard(inst, 'command $id', () => f.call(args));
    _commitOpen();
    host.requestRepaint();
    changed();
    return true;
  }

  // ---- formats ----
  List<FormatInfo> get importers => [
        for (final e in _importers.values)
          if (_instances[e.pluginId]?.importers.containsKey(e.contribution.id) == true)
            FormatInfo(e.contribution, e.pluginId)
      ];

  List<FormatInfo> get exporters => [
        for (final e in _exporters.values)
          if (_instances[e.pluginId]?.exporters.containsKey(e.contribution.id) == true)
            FormatInfo(e.contribution, e.pluginId)
      ];

  FormatInfo? importerFor(String filename) {
    final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
    final matches = importers.where((f) => f.meta.extensions.contains(ext)).toList()
      ..sort((a, b) => b.meta.priority - a.meta.priority);
    return matches.firstOrNull;
  }

  /// Imports a file with the matching importer plugin. Returns the document,
  /// or throws [ScriptError].
  Document importFile(Uint8List bytes, String filename, {String? importerId}) {
    final info = importerId == null
        ? importerFor(filename)
        : importers.where((i) => i.id == importerId).firstOrNull;
    if (info == null) throw ScriptError('no importer for "$filename"');
    final inst = _instances[info.pluginId]!;
    final f = inst.importers[info.id]!;
    final Object? r;
    try {
      r = f.call([bytes, filename]);
    } catch (e) {
      log(inst.id, 'error', 'import: $e');
      rethrow;
    }
    final doc = r is HostObject && r.value is Document ? r.value as Document : null;
    if (doc == null) throw ScriptError('importer ${info.id} did not return a document', inst.id);
    doc.history.clear();
    doc.dirty = false;
    return doc;
  }

  Uint8List exportDocument(Document doc, String exporterId, Map<String, Object?> options) {
    final info = exporters.where((e) => e.id == exporterId).firstOrNull;
    if (info == null) throw ScriptError('unknown exporter $exporterId');
    final inst = _instances[info.pluginId]!;
    final f = inst.exporters[info.id]!;
    final r = f.call([HostObject('Document', doc), options]);
    if (r is String) return ByteString.toBytes(r);
    if (r is List) return Uint8List.fromList(r.cast<int>());
    throw ScriptError('exporter ${info.id} must return a byte string', inst.id);
  }

  Map<String, Object?> exporterDefaults(String exporterId) {
    final e = _exporters[exporterId];
    return {
      for (final f in e?.contribution.options ?? const <Map<String, Object?>>[])
        if (f['id'] != null && f.containsKey('default')) f['id'] as String: f['default']
    };
  }

  // ---- panels ----
  List<PanelInfo> get panels => [
        for (final e in _panels.values)
          if (_instances[e.pluginId]?.panels.containsKey(e.contribution.id) == true)
            PanelInfo(e.contribution, e.pluginId)
      ];

  List<Map<String, Object?>> buildPanel(String id) {
    final e = _panels[id];
    final inst = e == null ? null : _instances[e.pluginId];
    final build = inst?.panels[id]?['build'];
    if (inst == null || build == null) return const [];
    final r = _guard(inst, 'panel $id', () => build.call());
    if (r is! List) return const [];
    return [for (final f in r) if (f is Map) _stringKeys(f)];
  }

  static Map<String, Object?> _stringKeys(Map m) => {
        for (final e in m.entries)
          e.key.toString(): e.value is Map
              ? _stringKeys(e.value as Map)
              : e.value is List
                  ? [for (final v in e.value as List) v is Map ? _stringKeys(v) : v]
                  : e.value
      };

  void panelEvent(String panelId, String handler, List<Object?> args) {
    final e = _panels[panelId];
    final inst = e == null ? null : _instances[e.pluginId];
    final f = inst?.panels[panelId]?[handler];
    if (inst == null || f == null) return;
    _guard(inst, 'panel $panelId.$handler', () => f.call(args));
    _commitOpen();
    refreshPanel(panelId);
    host.requestRepaint();
  }

  void refreshPanel(String id) {
    panelRevisions[id] = (panelRevisions[id] ?? 0) + 1;
    changed();
  }

  // ---- overlays ----
  void setOverlay(String pluginId, String key, List<OverlayItem> items) {
    final k = '$pluginId:$key';
    if (items.isEmpty) {
      _overlays.remove(k);
    } else {
      _overlays[k] = items;
    }
    overlayRevision++;
    host.requestRepaint();
  }

  Iterable<OverlayItem> get overlayItems => _overlays.values.expand((l) => l);

  // ---- snapping ----
  (double, double) snapPoint(double x, double y, {String? source, List<Object?> extra = const []}) {
    if (!snapEnabled) return (x, y);
    for (final inst in _instances.values) {
      for (final f in inst.snapProviders.values) {
        final r = _guard(inst, 'snap', () => f.callMulti([x, y, source, ...extra]));
        if (r != null && r.length >= 2 && r[0] is num && r[1] is num) {
          x = (r[0] as num).toDouble();
          y = (r[1] as num).toDouble();
        }
      }
    }
    return (x, y);
  }

  // ---- events ----
  void emit(String event, [List<Object?> args = const []]) {
    for (final inst in _instances.values.toList()) {
      for (final f in inst.eventHandlers[event] ?? const <ScriptFunction>[]) {
        _guard(inst, 'event $event', () => f.call(args));
      }
    }
  }

  /// Tells the plugin system which document is active so document events
  /// can be forwarded to plugins.
  void observeDocument(Document? doc) {
    if (identical(doc, _observedDoc)) return;
    _observedDoc?.removeListener(_onDocChange);
    _observedDoc = doc;
    doc?.addListener(_onDocChange);
    emit('documentActivated', [if (doc != null) HostObject('Document', doc)]);
  }

  bool _emitting = false;
  void _onDocChange(DocumentChange c) {
    if (_emitting) return;
    _emitting = true;
    try {
      final name = switch (c) {
        PixelsChanged() => 'pixelsChanged',
        StructureChanged() => 'structureChanged',
        SelectionChanged() => 'selectionChanged',
        ActiveChanged() => 'activeChanged',
        HistoryChanged() => 'historyChanged',
      };
      emit(name);
    } finally {
      _emitting = false;
    }
  }

  // ---- timers ----
  int startTimer(PluginInstance inst, int ms, bool repeat, ScriptFunction f) {
    final id = ++_timerIds;
    inst.timers[id] = host.startTimer(ms.clamp(1, 1 << 30), repeat, () {
      if (!repeat) inst.timers.remove(id);
      final r = _guard(inst, 'timer', () => f.call());
      if (r == false) cancelTimer(inst, id);
      host.requestRepaint();
    });
    return id;
  }

  void cancelTimer(PluginInstance inst, int id) => inst.timers.remove(id)?.cancel();

  T? runGuarded<T>(PluginInstance inst, String what, T Function() f) => _guard(inst, what, f);

  void savePluginSettings(PluginInstance inst) =>
      host.saveSettings('plugin:${inst.id}', inst.settings);
}
