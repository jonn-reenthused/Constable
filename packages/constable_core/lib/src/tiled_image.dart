import 'dart:typed_data';

import 'geometry.dart';
import 'pixel_buffer.dart';

const int tileSize = 64;

/// Receives the pre-modification contents of a tile the first time it is
/// written during a transaction. `null` means the tile did not exist.
typedef TileRecorder = void Function(TiledImage image, int index, Uint32List? before);

/// Sparse ARGB image stored as 64x64 tiles.
class TiledImage {
  int _width, _height;
  int _cols, _rows;
  final Map<int, Uint32List> _tiles = {};
  TileRecorder? _recorder;
  final Set<int> _recorded = {};
  IRect _dirty = IRect.empty;
  int version = 0;

  TiledImage(int width, int height)
      : _width = width,
        _height = height,
        _cols = (width + tileSize - 1) ~/ tileSize,
        _rows = (height + tileSize - 1) ~/ tileSize;

  int get width => _width;
  int get height => _height;
  int get columns => _cols;
  int get rows => _rows;
  Iterable<int> get tileIndices => _tiles.keys;
  Uint32List? tile(int index) => _tiles[index];

  bool inBounds(int x, int y) => x >= 0 && y >= 0 && x < _width && y < _height;

  int get(int x, int y) {
    if (!inBounds(x, y)) return 0;
    final t = _tiles[(y ~/ tileSize) * _cols + x ~/ tileSize];
    if (t == null) return 0;
    return t[(y % tileSize) * tileSize + x % tileSize];
  }

  /// Starts reporting first writes of each tile to [recorder].
  void beginRecording(TileRecorder recorder) {
    _recorder = recorder;
    _recorded.clear();
  }

  void endRecording() {
    _recorder = null;
    _recorded.clear();
  }

  bool get isRecording => _recorder != null;

  void _record(int index, Uint32List? t) {
    if (_recorder != null && _recorded.add(index)) {
      _recorder!(this, index, t == null ? null : Uint32List.fromList(t));
    }
  }

  void set(int x, int y, int c) {
    if (!inBounds(x, y)) return;
    final index = (y ~/ tileSize) * _cols + x ~/ tileSize;
    final i = (y % tileSize) * tileSize + x % tileSize;
    var t = _tiles[index];
    if (t == null) {
      if (c == 0) return;
      _record(index, null);
      t = _tiles[index] = Uint32List(tileSize * tileSize);
    } else {
      if (t[i] == c) return;
      _record(index, t);
    }
    t[i] = c;
    _markDirty(x, y);
  }

  void _markDirty(int x, int y) {
    _dirty = _dirty.expandToInclude(x, y);
    version++;
  }

  void markDirty(IRect r) {
    _dirty = _dirty.union(r.intersect(IRect(0, 0, _width, _height)));
    version++;
  }

  /// Returns and clears the accumulated dirty region.
  IRect takeDirty() {
    final d = _dirty;
    _dirty = IRect.empty;
    return d;
  }

  /// Restores raw tile contents (used by undo). Bypasses the recorder.
  void restoreTile(int index, Uint32List? data) {
    if (data == null) {
      _tiles.remove(index);
    } else {
      _tiles[index] = Uint32List.fromList(data);
    }
    final tx = (index % _cols) * tileSize, ty = (index ~/ _cols) * tileSize;
    markDirty(IRect(tx, ty, tx + tileSize, ty + tileSize));
  }

  void clear() {
    for (final i in _tiles.keys.toList()) {
      _record(i, _tiles[i]);
      _tiles.remove(i);
    }
    markDirty(IRect(0, 0, _width, _height));
  }

  PixelBuffer toBuffer([IRect? region]) {
    final r = region ?? IRect(0, 0, _width, _height);
    final out = PixelBuffer(r.width, r.height);
    for (var y = 0; y < r.height; y++) {
      for (var x = 0; x < r.width; x++) {
        out.data[y * r.width + x] = get(r.left + x, r.top + y);
      }
    }
    return out;
  }

  void writeBuffer(PixelBuffer src, [int dx = 0, int dy = 0]) {
    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        set(dx + x, dy + y, src.data[y * src.width + x]);
      }
    }
  }

  TiledImage clone() {
    final out = TiledImage(_width, _height);
    _tiles.forEach((k, v) => out._tiles[k] = Uint32List.fromList(v));
    return out;
  }

  /// Resizes the canvas, keeping content anchored at [offsetX], [offsetY].
  void resize(int width, int height, {int offsetX = 0, int offsetY = 0}) {
    final old = toBuffer();
    _tiles.clear();
    _width = width;
    _height = height;
    _cols = (width + tileSize - 1) ~/ tileSize;
    _rows = (height + tileSize - 1) ~/ tileSize;
    final saved = _recorder;
    _recorder = null;
    writeBuffer(old, offsetX, offsetY);
    _recorder = saved;
    _recorded.clear();
    markDirty(IRect(0, 0, width, height));
  }

  bool get isEmpty {
    for (final t in _tiles.values) {
      for (final v in t) {
        if (v != 0) return false;
      }
    }
    return true;
  }
}
