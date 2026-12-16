import 'dart:typed_data';

import 'document.dart';
import 'mask.dart';
import 'vector.dart';

abstract class _Step {
  void seal(Document d);
  void undo(Document d);
  void redo(Document d);
}

class _TileStep extends _Step {
  final Map<String, Map<int, Uint32List?>> before = {};
  final Map<String, Map<int, Uint32List?>> after = {};

  @override
  void seal(Document d) {
    before.forEach((key, tiles) {
      final cel = d.celForKey(key);
      after[key] = {
        for (final i in tiles.keys)
          i: cel?.image.tile(i) == null ? null : Uint32List.fromList(cel!.image.tile(i)!)
      };
    });
  }

  void _apply(Document d, Map<String, Map<int, Uint32List?>> states) {
    states.forEach((key, tiles) {
      final cel = d.celForKey(key, create: true)!;
      tiles.forEach(cel.image.restoreTile);
    });
  }

  @override
  void undo(Document d) => _apply(d, before);
  @override
  void redo(Document d) => _apply(d, after);
}

class _VectorStep extends _Step {
  final Map<String, List<VectorPath>> before = {};
  final Map<String, List<VectorPath>> after = {};

  @override
  void seal(Document d) {
    for (final key in before.keys) {
      after[key] = [for (final p in d.celForKey(key)?.paths ?? const <VectorPath>[]) p.clone()];
    }
  }

  void _apply(Document d, Map<String, List<VectorPath>> states) {
    states.forEach((key, paths) {
      final cel = d.celForKey(key, create: true)!;
      cel.paths
        ..clear()
        ..addAll([for (final p in paths) p.clone()]);
      cel.markVectorsChanged();
    });
  }

  @override
  void undo(Document d) => _apply(d, before);
  @override
  void redo(Document d) => _apply(d, after);
}

class _SelectionStep extends _Step {
  final Mask? before;
  Mask? after;
  _SelectionStep(this.before);

  @override
  void seal(Document d) => after = d.selection?.clone();
  @override
  void undo(Document d) => d.restoreSelection(before?.clone());
  @override
  void redo(Document d) => d.restoreSelection(after?.clone());
}

class _StructureStep extends _Step {
  final DocumentSnapshot before;
  late DocumentSnapshot after;
  _StructureStep(this.before);

  @override
  void seal(Document d) => after = d.snapshot();
  @override
  void undo(Document d) => d.restore(before);
  @override
  void redo(Document d) => d.restore(after);
}

class HistoryEntry {
  final String name;
  final List<_Step> _steps = [];
  HistoryEntry(this.name);
  bool get isEmpty => _steps.isEmpty;
}

/// Transactional undo/redo for a [Document].
class History {
  final Document doc;
  final List<HistoryEntry> _undo = [];
  final List<HistoryEntry> _redo = [];
  HistoryEntry? _current;
  int _depth = 0;
  int maxEntries = 100;

  History(this.doc);

  bool get inTransaction => _current != null;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String? get undoName => _undo.isEmpty ? null : _undo.last.name;
  String? get redoName => _redo.isEmpty ? null : _redo.last.name;
  List<String> get entryNames => [for (final e in _undo) e.name];

  /// Number of entries on the undo stack.
  int get depth => _undo.length;

  /// Entry names on the redo stack, nearest first.
  List<String> get redoNames => [for (final e in _redo.reversed) e.name];

  /// Undoes or redoes until the undo stack holds [count] entries.
  void jumpTo(int count) {
    while (_undo.length > count && canUndo) {
      undo();
    }
    while (_undo.length < count && canRedo) {
      redo();
    }
  }

  T transaction<T>(String name, T Function() body) {
    begin(name);
    var ok = false;
    try {
      final r = body();
      ok = true;
      return r;
    } finally {
      ok ? commit() : abort();
    }
  }

  void begin(String name) {
    if (_depth++ == 0) {
      _current = HistoryEntry(name);
      _startRecording();
    }
  }

  void commit() {
    if (_depth == 0) return;
    if (--_depth > 0) return;
    final e = _finish();
    if (!e.isEmpty) {
      _undo.add(e);
      _redo.clear();
      if (_undo.length > maxEntries) _undo.removeAt(0);
    }
    doc.notify(const HistoryChanged());
  }

  /// Reverts everything done in the current (outermost) transaction.
  void abort() {
    if (_depth == 0) return;
    _depth = 0;
    final e = _finish();
    for (final s in e._steps.reversed) {
      s.undo(doc);
    }
    doc.notify(const PixelsChanged());
  }

  HistoryEntry _finish() {
    final e = _current!;
    _current = null;
    _stopRecording();
    if (e._steps.isNotEmpty) e._steps.last.seal(doc);
    return e;
  }

  void undo() {
    if (inTransaction || _undo.isEmpty) return;
    final e = _undo.removeLast();
    for (final s in e._steps.reversed) {
      s.undo(doc);
    }
    _redo.add(e);
    doc.notify(const PixelsChanged());
    doc.notify(const HistoryChanged());
  }

  void redo() {
    if (inTransaction || _redo.isEmpty) return;
    final e = _redo.removeLast();
    for (final s in e._steps) {
      s.redo(doc);
    }
    _undo.add(e);
    doc.notify(const PixelsChanged());
    doc.notify(const HistoryChanged());
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    doc.notify(const HistoryChanged());
  }

  // ---- recording ----
  T _push<T extends _Step>(T step) {
    final steps = _current!._steps;
    if (steps.isNotEmpty) steps.last.seal(doc);
    steps.add(step);
    return step;
  }

  void _startRecording() {
    for (final e in doc.celEntries) {
      attachCel(e.key, e.value);
    }
  }

  void _stopRecording() {
    for (final e in doc.celEntries) {
      e.value.image.endRecording();
    }
  }

  /// Hooks a cel into the active transaction (called for newly created cels).
  void attachCel(String key, Cel cel) {
    if (!inTransaction) return;
    cel.image.beginRecording((img, index, before) {
      final cur = _current;
      if (cur == null) return;
      final last = cur._steps.isEmpty ? null : cur._steps.last;
      final step = last is _TileStep ? last : _push(_TileStep());
      step.before.putIfAbsent(key, () => {})[index] = before;
    });
  }

  void _restartTileRecording() {
    for (final e in doc.celEntries) {
      e.value.image.endRecording();
      attachCel(e.key, e.value);
    }
  }

  void recordStructure() {
    if (!inTransaction) return;
    final last = _current!._steps.isEmpty ? null : _current!._steps.last;
    if (last is _StructureStep) return;
    _push(_StructureStep(doc.snapshot()));
    _restartTileRecording();
  }

  void recordSelection(Mask? before) {
    if (!inTransaction) return;
    final last = _current!._steps.isEmpty ? null : _current!._steps.last;
    if (last is _SelectionStep) return;
    _push(_SelectionStep(before?.clone()));
  }

  void recordVectors(String celKey, Cel cel) {
    if (!inTransaction) return;
    final last = _current!._steps.isEmpty ? null : _current!._steps.last;
    final step = last is _VectorStep ? last : _push(_VectorStep());
    step.before.putIfAbsent(celKey, () => [for (final p in cel.paths) p.clone()]);
  }
}
