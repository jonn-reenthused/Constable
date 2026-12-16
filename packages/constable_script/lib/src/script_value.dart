import 'dart:typed_data';

/// A host function callable from scripts. Receives converted arguments and
/// returns a value, a [MultiValue] or null.
typedef HostFunction = Object? Function(List<Object?> args);

/// Several return values.
class MultiValue {
  final List<Object?> values;
  const MultiValue(this.values);
}

/// An error raised by host code and surfaced to the script as a Lua error.
class ScriptError implements Exception {
  final String message;
  final String? pluginId;
  ScriptError(this.message, [this.pluginId]);
  @override
  String toString() => pluginId == null ? message : '[$pluginId] $message';
}

/// A script function handle that can be called from Dart.
abstract class ScriptFunction {
  List<Object?> callMulti(List<Object?> args);
  Object? call([List<Object?> args = const []]) {
    final r = callMulti(args);
    return r.isEmpty ? null : r.first;
  }

  void release();
}

/// An opaque host object exposed to scripts as userdata with methods.
class HostObject {
  final String type;
  final Object value;
  const HostObject(this.type, this.value);
}

/// Byte string helpers: Lua strings hold binary data as Latin-1 code units.
abstract final class ByteString {
  static String fromBytes(List<int> bytes) {
    if (bytes.length < 65536) return String.fromCharCodes(bytes);
    final b = StringBuffer();
    for (var i = 0; i < bytes.length; i += 65536) {
      b.write(String.fromCharCodes(bytes, i, i + 65536 > bytes.length ? bytes.length : i + 65536));
    }
    return b.toString();
  }

  static Uint8List toBytes(String s) {
    final out = Uint8List(s.length);
    for (var i = 0; i < s.length; i++) {
      out[i] = s.codeUnitAt(i) & 0xFF;
    }
    return out;
  }
}

/// Argument access helpers with script-friendly errors.
extension ScriptArgs on List<Object?> {
  Object? arg(int i) => i < length ? this[i] : null;

  int int_(int i, String name, [int? def]) {
    final v = arg(i);
    if (v is int) return v;
    if (v is double && v.isFinite) return v.floor();
    if (v == null && def != null) return def;
    throw ScriptError('bad argument #${i + 1} ($name): integer expected, got ${typeName(v)}');
  }

  double num_(int i, String name, [double? def]) {
    final v = arg(i);
    if (v is num) return v.toDouble();
    if (v == null && def != null) return def;
    throw ScriptError('bad argument #${i + 1} ($name): number expected, got ${typeName(v)}');
  }

  String str(int i, String name, [String? def]) {
    final v = arg(i);
    if (v is String) return v;
    if (v is num) return v.toString();
    if (v == null && def != null) return def;
    throw ScriptError('bad argument #${i + 1} ($name): string expected, got ${typeName(v)}');
  }

  bool bool_(int i, [bool def = false]) {
    final v = arg(i);
    return v == null ? def : v != false;
  }

  Map<Object?, Object?> table(int i, String name, {bool optional = false}) {
    final v = arg(i);
    if (v is Map) return v.cast<Object?, Object?>();
    if (v is List) return {for (var k = 0; k < v.length; k++) k + 1: v[k]};
    if (v == null && optional) return const {};
    throw ScriptError('bad argument #${i + 1} ($name): table expected, got ${typeName(v)}');
  }

  List<Object?> list(int i, String name, {bool optional = false}) {
    final v = arg(i);
    if (v is List) return v.cast<Object?>();
    if (v is Map && v.isEmpty) return const [];
    if (v == null && optional) return const [];
    throw ScriptError('bad argument #${i + 1} ($name): array expected, got ${typeName(v)}');
  }

  ScriptFunction fn(int i, String name) {
    final v = arg(i);
    if (v is ScriptFunction) return v;
    throw ScriptError('bad argument #${i + 1} ($name): function expected, got ${typeName(v)}');
  }

  T obj<T>(int i, String type) {
    final v = arg(i);
    if (v is HostObject && v.type == type && v.value is T) return v.value as T;
    throw ScriptError('bad argument #${i + 1}: $type expected, got ${typeName(v)}');
  }

  static String typeName(Object? v) => switch (v) {
        null => 'nil',
        bool() => 'boolean',
        num() => 'number',
        String() => 'string',
        List() || Map() => 'table',
        ScriptFunction() => 'function',
        HostObject(:final type) => type,
        _ => v.runtimeType.toString(),
      };
}

/// Option-table helpers.
extension ScriptTable on Map<Object?, Object?> {
  T? opt<T>(String key) {
    final v = this[key];
    if (v is T) return v;
    return null;
  }

  int intOr(String key, int def) {
    final v = this[key];
    return v is num ? v.floor() : def;
  }

  double numOr(String key, double def) {
    final v = this[key];
    return v is num ? v.toDouble() : def;
  }

  bool boolOr(String key, bool def) {
    final v = this[key];
    return v is bool ? v : def;
  }

  String? strOr(String key, [String? def]) {
    final v = this[key];
    return v is String ? v : def;
  }
}
