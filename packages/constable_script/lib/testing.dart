/// Headless [HostContext] for running plugins in tests and tools.
library;

import 'dart:typed_data';

import 'package:constable_core/constable_core.dart';

import 'constable_script.dart';

class _ManualTimer implements HostTimer {
  final HeadlessHost host;
  final int interval;
  final bool repeat;
  final void Function() tick;
  bool cancelled = false;
  _ManualTimer(this.host, this.interval, this.repeat, this.tick);
  @override
  void cancel() => cancelled = true;
}

class HeadlessHost implements HostContext {
  @override
  final List<Document> documents = [];
  Document? _active;
  @override
  double zoom = 8;
  final List<String> notifications = [];
  final List<DialogRequest> dialogs = [];
  final Map<String, Map<String, Object?>> settings = {};
  final List<_ManualTimer> _timers = [];
  int repaints = 0;

  /// When set, dialogs are answered immediately with this function's result.
  Map<String, Object?>? Function(DialogRequest r)? dialogResponder;

  /// When set, rich-text edit sessions are answered with this function's
  /// result (`{x, y, runs}` to commit, null to cancel).
  Map<String, Object?>? Function(TextEditRequest r)? richTextResponder;
  final List<TextEditRequest> textEdits = [];

  late final PluginManager plugins = PluginManager(this);

  @override
  Document? get activeDocument => _active;

  Document newDocument(int width, int height) {
    final d = Document(width: width, height: height);
    openDocument(d);
    return d;
  }

  @override
  void openDocument(Document doc) {
    documents.add(doc);
    activateDocument(doc);
  }

  @override
  void activateDocument(Document doc) {
    _active = doc;
    plugins.observeDocument(doc);
  }

  @override
  void requestRepaint() => repaints++;

  @override
  void notify(String message, {String level = 'info'}) => notifications.add('[$level] $message');

  @override
  void showDialog(DialogRequest request) {
    dialogs.add(request);
    if (dialogResponder != null) request.onClose(dialogResponder!(request));
  }

  @override
  HostTimer startTimer(int intervalMs, bool repeat, void Function() onTick) {
    final t = _ManualTimer(this, intervalMs, repeat, onTick);
    _timers.add(t);
    return t;
  }

  /// Fires every live timer once.
  void tickTimers() {
    for (final t in List.of(_timers)) {
      if (t.cancelled) continue;
      t.tick();
      if (!t.repeat) t.cancelled = true;
    }
    _timers.removeWhere((t) => t.cancelled);
  }

  int get activeTimers => _timers.where((t) => !t.cancelled).length;

  /// Files returned by [pickFile], keyed by name; the first is used.
  final Map<String, Uint8List> pickableFiles = {};
  final Map<String, Uint8List> savedFiles = {};

  @override
  void pickFile(List<String> extensions, void Function(Uint8List? bytes, String? name) onPicked) {
    if (pickableFiles.isEmpty) return onPicked(null, null);
    final e = pickableFiles.entries.first;
    pickableFiles.remove(e.key);
    onPicked(e.value, e.key);
  }

  @override
  void saveFile(Uint8List bytes, String name) => savedFiles[name] = bytes;

  @override
  void editRichText(TextEditRequest request) {
    textEdits.add(request);
    if (richTextResponder != null) request.onDone(richTextResponder!(request));
  }

  @override
  void rasterizeText(List<TextRun> runs, void Function(PixelBuffer? image) onDone) {
    // Headless approximation: bitmap-font render per run, laid out in a row.
    final parts = <PixelBuffer>[];
    for (final r in runs) {
      final text = (r['text'] ?? '').toString();
      if (text.isEmpty) continue;
      final size = r['size'] is num ? r['size'] as num : 8;
      parts.add(BitmapFont.render(text,
          scale: (size / 8).ceil().clamp(1, 64),
          color: r['color'] is num ? (r['color'] as num).toInt() : 0xFFFFFFFF));
    }
    if (parts.isEmpty) return onDone(null);
    final w = parts.fold<int>(0, (s, p) => s + p.width);
    final h = parts.fold<int>(0, (s, p) => p.height > s ? p.height : s);
    final out = PixelBuffer(w, h);
    var x = 0;
    for (final p in parts) {
      out.drawOver(p, x, 0);
      x += p.width;
    }
    onDone(out);
  }

  @override
  Map<String, Object?> loadSettings(String namespace) => Map.of(settings[namespace] ?? const {});

  @override
  void saveSettings(String namespace, Map<String, Object?> values) => settings[namespace] = Map.of(values);

  // ---- tool helpers ----
  void click(double x, double y, {String button = 'primary', bool shift = false, bool alt = false, bool ctrl = false}) {
    final e = ToolEvent(x: x + 0.5, y: y + 0.5, button: button, shift: shift, alt: alt, ctrl: ctrl);
    plugins.pointerDown(e);
    plugins.pointerUp(e);
  }

  void drag(List<(double, double)> points, {String button = 'primary', bool shift = false, bool alt = false}) {
    ToolEvent ev((double, double) p) =>
        ToolEvent(x: p.$1 + 0.5, y: p.$2 + 0.5, button: button, shift: shift, alt: alt);
    plugins.pointerDown(ev(points.first));
    for (final p in points.skip(1)) {
      plugins.pointerMove(ev(p));
    }
    plugins.pointerUp(ev(points.last));
  }

  /// Plugin errors and error notifications so far.
  List<String> get errors => [
        ...notifications.where((n) => n.startsWith('[error]')),
        for (final l in plugins.logs.where((l) => l.level == 'error')) l.toString(),
      ];
}
