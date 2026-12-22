import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'document_view.dart';
import 'plugin_storage.dart';
import 'settings_store.dart';
import 'ui/dialogs.dart';

class _Timer implements HostTimer {
  final Timer timer;
  _Timer(this.timer);
  @override
  void cancel() => timer.cancel();
}

/// Application state. Implements [HostContext] so plugins can reach the UI.
class AppState extends ChangeNotifier implements HostContext {
  final SettingsStore settings;
  final PluginStorage storage;
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey();
  final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey();
  final List<DocumentView> views = [];
  int _active = -1;
  late final PluginManager plugins = PluginManager(this);
  final ValueNotifier<int> repaint = ValueNotifier(0);
  bool _repaintScheduled = false;

  AppState(this.settings) : storage = PluginStorage(settings) {
    plugins.addListener(notifyListeners);
  }

  /// Loads bundled and user plugins.
  Future<void> loadPlugins() async {
    try {
      final bundle = await rootBundle.loadString('assets/plugins/bundled.json');
      for (final p in PluginPackage.decodeBundle(bundle)) {
        plugins.addPackage(p);
      }
    } catch (e) {
      notify('Could not load bundled plugins: $e', level: 'error');
    }
    for (final p in await storage.loadUserPlugins()) {
      plugins.addPackage(p);
    }
    plugins.reloadAll();
  }

  Future<void> reloadUserPlugins() async {
    for (final p in plugins.packages.where((p) => p.source == PluginSource.user).toList()) {
      plugins.removePackage(p.id, PluginSource.user);
    }
    for (final p in await storage.loadUserPlugins()) {
      plugins.addPackage(p);
    }
    plugins.reloadAll();
  }

  DocumentView? get activeView => _active >= 0 && _active < views.length ? views[_active] : null;
  int get activeIndex => _active;

  // ---- HostContext ----
  @override
  Document? get activeDocument => activeView?.doc;

  @override
  List<Document> get documents => [for (final v in views) v.doc];

  /// Cache of rasterized text-layer specs, filled asynchronously. A miss
  /// schedules a render and the affected view re-invalidates when it lands.
  final Map<String, PixelBuffer?> _textCache = {};
  final Set<String> _textPending = {};

  @override
  void openDocument(Document doc) {
    late final DocumentView v;
    v = DocumentView(doc, textRasterizer: (spec) {
      final key = jsonEncode(spec.toJson());
      if (_textCache.containsKey(key)) return _textCache[key];
      if (_textPending.add(key)) {
        rasterizeText([for (final r in spec.runs) r.toJson()], (buf) {
          _textCache[key] = buf;
          _textPending.remove(key);
          v.invalidate();
        });
      }
      return null;
    });
    v.addListener(_onViewChange);
    views.add(v);
    _setActive(views.length - 1);
  }

  @override
  void activateDocument(Document doc) {
    final i = views.indexWhere((v) => identical(v.doc, doc));
    if (i >= 0) _setActive(i);
  }

  void activateIndex(int i) => _setActive(i);

  void _setActive(int i) {
    if (i == _active) return;
    plugins.cancelTool();
    _active = i;
    plugins.observeDocument(activeDocument);
    notifyListeners();
  }

  void _onViewChange() => requestRepaint();

  Future<void> closeDocument(int index) async {
    final v = views[index];
    if (v.doc.dirty) {
      final ok = await confirm(navigatorKey.currentContext!, 'Close "${v.doc.name}"?',
          'The document has unsaved changes.', 'Discard');
      if (!ok) return;
    }
    views.removeAt(index);
    v.removeListener(_onViewChange);
    v.dispose();
    final next = views.isEmpty ? -1 : index.clamp(0, views.length - 1);
    _active = -2;
    _setActive(next);
  }

  @override
  double get zoom => activeView?.zoom ?? 1;

  @override
  void requestRepaint() {
    if (_repaintScheduled) return;
    _repaintScheduled = true;
    scheduleMicrotask(() {
      _repaintScheduled = false;
      repaint.value++;
    });
  }

  @override
  void notify(String message, {String level = 'info'}) {
    final m = messengerKey.currentState;
    if (m == null) {
      debugPrint('[$level] $message');
      return;
    }
    final scheme = Theme.of(m.context).colorScheme;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: level == 'error'
          ? scheme.error
          : level == 'warning'
              ? Colors.orange.shade800
              : null,
      duration: Duration(seconds: level == 'error' ? 6 : 2),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  void showDialog(DialogRequest request) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return request.onClose(null);
    showSchemaDialog(ctx, request);
  }

  @override
  HostTimer startTimer(int intervalMs, bool repeat, void Function() onTick) {
    final d = Duration(milliseconds: intervalMs);
    return _Timer(repeat ? Timer.periodic(d, (_) => onTick()) : Timer(d, onTick));
  }

  @override
  Map<String, Object?> loadSettings(String namespace) => settings.read(namespace);

  @override
  void saveSettings(String namespace, Map<String, Object?> values) => settings.write(namespace, values);

  @override
  void pickFile(List<String> extensions, void Function(Uint8List? bytes, String? name) onPicked) async {
    try {
      final file = await openFile(acceptedTypeGroups: [
        XTypeGroup(label: 'Files', extensions: extensions.isEmpty ? null : extensions),
      ]);
      if (file == null) return onPicked(null, null);
      onPicked(await file.readAsBytes(), file.name);
    } catch (err) {
      notify('Open failed: $err');
      onPicked(null, null);
    }
  }

  @override
  void saveFile(Uint8List bytes, String name) => saveBytes(bytes, name);

  /// The live canvas rich-text editing session, if any. [CanvasView]
  /// renders a [TextBoxOverlay] for it.
  TextEditRequest? textEdit;
  Layer? _textEditHidden;
  Document? _textEditDoc;

  @override
  void editRichText(TextEditRequest request) {
    if (textEdit != null) finishTextEdit(null);
    final doc = activeDocument;
    _textEditHidden = null;
    _textEditDoc = doc;
    final li = request.layerIndex;
    if (doc != null && li != null && li >= 0 && li < doc.layers.length) {
      final l = doc.layers[li];
      if (l.visible) {
        l.visible = false;
        doc.notify(const StructureChanged());
        _textEditHidden = l;
      }
    }
    textEdit = request;
    notifyListeners();
  }

  /// Ends the current text-edit session, restoring any hidden layer and
  /// reporting [result] (`{x, y, runs}` on commit, null on cancel).
  void finishTextEdit(Map<String, Object?>? result) {
    final req = textEdit;
    if (req == null) return;
    textEdit = null;
    final hidden = _textEditHidden;
    _textEditHidden = null;
    if (hidden != null && !hidden.visible) {
      hidden.visible = true;
      _textEditDoc?.notify(const StructureChanged());
    }
    _textEditDoc = null;
    notifyListeners();
    req.onDone(result);
  }

  @override
  void rasterizeText(List<TextRun> runs, void Function(PixelBuffer? image) onDone) async {
    final span = TextSpan(children: [
      for (final r in runs)
        TextSpan(
          text: (r['text'] ?? '').toString(),
          style: TextStyle(
            fontFamily: r['font']?.toString(),
            fontSize: (r['size'] as num?)?.toDouble() ?? 8,
            fontWeight: r['bold'] == true ? FontWeight.bold : FontWeight.normal,
            fontStyle: r['italic'] == true ? FontStyle.italic : FontStyle.normal,
            color: Color((r['color'] as num?)?.toInt() ?? 0xFFFFFFFF),
            height: 1.0,
          ),
        ),
    ]);
    final tp = TextPainter(text: span, textDirection: TextDirection.ltr)..layout();
    final w = tp.width.ceil(), h = tp.height.ceil();
    if (w <= 0 || h <= 0) return onDone(null);
    final rec = ui.PictureRecorder();
    tp.paint(Canvas(rec), Offset.zero);
    final img = await rec.endRecording().toImage(w, h);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    img.dispose();
    onDone(bytes == null ? null : PixelBuffer.fromRgbaBytes(w, h, bytes.buffer.asUint8List()));
  }

  /// Saves bytes with a native save dialog, or downloads them on the web.
  Future<bool> saveBytes(Uint8List bytes, String name, {String? path}) async {
    final ext = name.contains('.') ? name.split('.').last : '';
    try {
      if (kIsWeb) {
        await XFile.fromData(bytes, name: name).saveTo(name);
        return true;
      }
      final target = path ??
          (await getSaveLocation(suggestedName: name, acceptedTypeGroups: [
            XTypeGroup(label: ext.toUpperCase(), extensions: ext.isEmpty ? null : [ext]),
          ]))
              ?.path;
      if (target == null) return false;
      await XFile.fromData(bytes, name: name).saveTo(target);
      return true;
    } catch (e) {
      notify('Could not save: $e', level: 'error');
      return false;
    }
  }

  // ---- document commands ----
  void newDocument(int width, int height, {String name = 'Untitled', int? background}) {
    final d = Document(width: width, height: height, name: name);
    if (background != null && background >>> 24 != 0) {
      final img = d.activeCel!.image;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          img.set(x, y, background);
        }
      }
    }
    d.dirty = false;
    openDocument(d);
  }

  // ------------------------------------------------------------ recents
  static const _maxRecent = 10;
  static const _bookmarks = MethodChannel('constable/bookmarks');

  /// One recent-file entry: [path] plus a macOS security-scoped bookmark
  /// (base64) so sandboxed launches can reopen it.
  List<({String path, String? bookmark})> get recentFiles {
    final raw = settings.getString('recentFiles');
    if (raw == null) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          (path: (e as Map)['p'].toString(), bookmark: e['b'] as String?)
      ];
    } catch (_) {
      return [];
    }
  }

  void _saveRecent(List<({String path, String? bookmark})> l) => settings.setString(
      'recentFiles', jsonEncode([for (final e in l) {'p': e.path, 'b': e.bookmark}]));

  Future<String?> _makeBookmark(String path) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return null;
    try {
      return await _bookmarks.invokeMethod<String>('save', path);
    } catch (_) {
      return null;
    }
  }

  Future<void> _recordRecent(String path) async {
    final bookmark = await _makeBookmark(path);
    final l = recentFiles..removeWhere((e) => e.path == path);
    l.insert(0, (path: path, bookmark: bookmark));
    if (l.length > _maxRecent) l.length = _maxRecent;
    _saveRecent(l);
  }

  Future<void> openRecent(String path) async {
    try {
      var resolved = path;
      final entry = recentFiles.where((e) => e.path == path).firstOrNull;
      if (entry?.bookmark != null) {
        try {
          resolved = (await _bookmarks.invokeMethod<String>('resolve', entry!.bookmark!)) ?? path;
        } catch (_) {}
      }
      final file = XFile(resolved);
      await openBytes(await file.readAsBytes(), file.name, path: resolved);
    } catch (e) {
      final l = recentFiles..removeWhere((e) => e.path == path);
      _saveRecent(l);
      notifyListeners();
      notify('Could not open $path: $e', level: 'error');
    }
  }

  void clearRecent() {
    settings.remove('recentFiles');
    notifyListeners();
  }

  Future<void> openDocumentFiles() async {
    final exts = {
      ProjectFormat.extension,
      for (final i in plugins.importers) ...i.meta.extensions,
    }.toList();
    final files = await openFiles(acceptedTypeGroups: [
      XTypeGroup(label: 'Supported files', extensions: exts),
      const XTypeGroup(label: 'All files'),
    ]);
    for (final f in files) {
      await openBytes(await f.readAsBytes(), f.name, path: kIsWeb ? null : f.path);
    }
  }

  Future<void> openBytes(Uint8List bytes, String name, {String? path}) async {
    try {
      final Document doc;
      if (name.toLowerCase().endsWith('.${ProjectFormat.extension}')) {
        doc = ProjectFormat.decode(bytes);
        doc.path = path;
      } else {
        doc = plugins.importFile(bytes, name);
      }
      doc.name = name;
      if (path != null) await _recordRecent(path);
      openDocument(doc);
    } catch (e) {
      notify('Could not open $name: $e', level: 'error');
    }
  }

  Future<void> save({bool saveAs = false}) async {
    final d = activeDocument;
    if (d == null) return;
    final base = d.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    final name = '$base.${ProjectFormat.extension}';
    final ok = await saveBytes(ProjectFormat.encode(d), name,
        path: !saveAs && d.path != null && d.path!.endsWith(ProjectFormat.extension) ? d.path : null);
    if (ok) {
      d.name = name;
      d.dirty = false;
      notifyListeners();
      notify('Saved $name');
    }
  }

  Future<void> export(String exporterId, Map<String, Object?> options) async {
    final d = activeDocument;
    if (d == null) return;
    final info = plugins.exporters.firstWhere((e) => e.id == exporterId);
    try {
      final bytes = plugins.exportDocument(d, exporterId, options);
      final base = d.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      final ext = info.meta.extensions.isEmpty ? 'bin' : info.meta.extensions.first;
      if (await saveBytes(bytes, '$base.$ext')) notify('Exported $base.$ext');
    } catch (e) {
      notify('Export failed: $e', level: 'error');
    }
  }

  Future<void> installPlugin() async {
    final file = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'Plugin', extensions: ['zip'])]);
    if (file == null) return;
    try {
      final p = await storage.install(await file.readAsBytes());
      await reloadUserPlugins();
      notify('Installed ${p.manifest.name} ${p.manifest.version}');
    } catch (e) {
      notify('Could not install plugin: $e', level: 'error');
    }
  }

  Future<void> uninstallPlugin(String id) async {
    await storage.uninstall(id);
    await reloadUserPlugins();
  }

  void undo() => activeDocument?.history.undo();
  void redo() => activeDocument?.history.redo();

  void setPrimary(int c) {
    final d = activeDocument;
    if (d == null) return;
    d.primaryColor = c;
    d.notify(const ActiveChanged());
    notifyListeners();
  }

  void setSecondary(int c) {
    final d = activeDocument;
    if (d == null) return;
    d.secondaryColor = c;
    d.notify(const ActiveChanged());
    notifyListeners();
  }

  void swapColors() {
    final d = activeDocument;
    if (d == null) return;
    final p = d.primaryColor;
    d.primaryColor = d.secondaryColor;
    d.secondaryColor = p;
    d.notify(const ActiveChanged());
    notifyListeners();
  }
}
