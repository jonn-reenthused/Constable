import 'dart:convert';
import 'dart:typed_data';

import 'package:lua_dardo_plus/lua.dart';

import 'script_value.dart';

typedef ModuleLoader = String? Function(String name);

/// Methods exposed on a [HostObject] type. Each receives `self` as args[0].
typedef MethodTable = Map<String, HostFunction>;

/// A sandboxed Lua state with conversion between Lua and Dart values.
///
/// This is the only class that touches the Lua VM; the host API is written
/// against plain Dart values so the engine can be swapped.
class LuaRuntime {
  final String name;
  final LuaState _ls = LuaState.newState();
  final Map<String, MethodTable> _types = {};
  final Set<_LuaFunction> _refs = {};
  final Map<String, Object?> _loadedModules = {};
  final Map<String, Object?> _builtinModules = {};
  ModuleLoader? moduleLoader;
  void Function(String message)? onPrint;
  bool _disposed = false;

  /// Instruction budget for a single top-level call into the script.
  int instructionLimit;

  /// Wall-clock budget for a single top-level call into the script.
  /// Bounds legitimate-but-heavy work (e.g. per-pixel loops over large
  /// images) where a fixed instruction count can't distinguish it from a
  /// runaway loop.
  Duration executionLimit;

  LuaRuntime(this.name,
      {this.instructionLimit = 500000000,
      this.executionLimit = const Duration(seconds: 20)}) {
    _ls.openLibs();
    _sandbox();
  }

  void _sandbox() {
    for (final g in ['dofile', 'loadfile', 'coroutine', 'package', 'collectgarbage']) {
      _ls.pushNil();
      _ls.setGlobal(g);
    }
    _ls.getGlobal('os');
    final os = _ls.getTop();
    _ls.newTable();
    for (final k in ['clock', 'time', 'date', 'difftime']) {
      _ls.getField(os, k);
      _ls.setField(-2, k);
    }
    _ls.setGlobal('os');
    _ls.pop(1);
    _ls.getGlobal('string');
    _ls.pushNil();
    _ls.setField(-2, 'dump');
    _ls.pop(1);

    setGlobal('print', (List<Object?> args) {
      onPrint?.call(args.map(_toDisplay).join('\t'));
      return null;
    });
    setGlobal('load', (List<Object?> args) {
      final src = args.arg(0);
      if (src is! String) return const MultiValue([null, 'load: only string chunks are supported']);
      final chunkName = args.arg(1) is String ? args[1] as String : '=(load)';
      final r = _loadChunk(src, chunkName);
      if (r is String) return MultiValue([null, r]);
      return r;
    });
    setGlobal('require', (List<Object?> args) => require(args.str(0, 'name')));
  }

  static String _toDisplay(Object? v) => switch (v) {
        null => 'nil',
        double d when d == d.roundToDouble() && d.abs() < 1e15 => d.toStringAsFixed(1),
        HostObject(:final type) => '<$type>',
        ScriptFunction() => 'function',
        List() || Map() => 'table',
        _ => v.toString(),
      };

  void registerType(String type, MethodTable methods) {
    _types[type] = methods;
    _ls.newMetatable('constable.$type');
    final mt = _ls.getTop();
    _ls.newTable();
    methods.forEach((k, f) {
      _pushFunction(f);
      _ls.setField(-2, k);
    });
    _ls.setField(mt, '__index');
    _pushFunction((args) => '<$type>');
    _ls.setField(mt, '__tostring');
    _pushFunction((args) {
      final a = args.arg(0), b = args.arg(1);
      return a is HostObject && b is HostObject && identical(a.value, b.value);
    });
    _ls.setField(mt, '__eq');
    _ls.pop(1);
  }

  void setGlobal(String name, Object? value) {
    push(value);
    _ls.setGlobal(name);
  }

  Object? getGlobal(String name) {
    _ls.getGlobal(name);
    final v = toDart(-1);
    _ls.pop(1);
    return v;
  }

  /// Makes `require(name)` return [value].
  void registerModule(String name, Object? value) => _builtinModules[name] = value;

  Object? require(String name) {
    if (_builtinModules.containsKey(name)) return _builtinModules[name];
    if (_loadedModules.containsKey(name)) return _loadedModules[name];
    final src = moduleLoader?.call(name);
    if (src == null) throw ScriptError("module '$name' not found");
    _loadedModules[name] = true;
    final r = _loadChunk(src, '@$name.lua');
    if (r is String) throw ScriptError(r);
    final v = (r as ScriptFunction).call();
    r.release();
    _loadedModules[name] = v ?? true;
    return _loadedModules[name];
  }

  /// Compiles [source]; returns a [ScriptFunction] or an error message.
  Object _loadChunk(String source, String chunkName) {
    final st = _ls.load(Uint8List.fromList(utf8.encode(source)), chunkName, 't');
    if (st != ThreadStatus.luaOk) {
      final msg = _ls.toStr(-1) ?? 'syntax error';
      _ls.pop(1);
      return msg;
    }
    return _refTop();
  }

  /// Runs [source] as a chunk and returns its results.
  List<Object?> exec(String source, {String chunkName = '=chunk'}) {
    final r = _loadChunk(source, chunkName);
    if (r is String) throw ScriptError(r, name);
    final f = r as _LuaFunction;
    try {
      return f.callMulti(const []);
    } finally {
      f.release();
    }
  }

  // ---- conversion ----

  void push(Object? v) {
    switch (v) {
      case null:
        _ls.pushNil();
      case bool b:
        _ls.pushBoolean(b);
      case int i:
        _ls.pushInteger(i);
      case double d:
        _ls.pushNumber(d);
      case String s:
        _ls.pushString(s);
      case Uint8List bytes:
        _ls.pushString(ByteString.fromBytes(bytes));
      case List list:
        _ls.createTable(list.length, 0);
        for (var i = 0; i < list.length; i++) {
          push(list[i]);
          _ls.rawSetI(-2, i + 1);
        }
      case Map map:
        _ls.createTable(0, map.length);
        map.forEach((k, val) {
          push(k);
          push(val);
          _ls.rawSet(-3);
        });
      case _LuaFunction f:
        _ls.rawGetI(luaRegistryIndex, f.ref);
      case HostObject o:
        final ud = _ls.newUserdata<HostObject>();
        ud.data = o;
        if (_types.containsKey(o.type)) _ls.setMetatableAux('constable.${o.type}');
      case HostFunction f:
        _pushFunction(f);
      case MultiValue m:
        push(m.values.isEmpty ? null : m.values.first);
      default:
        throw ScriptError('cannot pass ${v.runtimeType} to Lua');
    }
  }

  void _pushFunction(HostFunction f) {
    _ls.pushDartFunction((ls) {
      final n = ls.getTop();
      final args = [for (var i = 1; i <= n; i++) toDart(i)];
      Object? r;
      try {
        r = f(args);
      } on LuaError {
        rethrow;
      } catch (e) {
        ls.pushString(e is ScriptError ? e.message : e.toString());
        return ls.error();
      } finally {
        for (final a in args) {
          if (a is _LuaFunction && !a.retained) a.release();
        }
      }
      if (r is MultiValue) {
        for (final v in r.values) {
          push(v);
        }
        return r.values.length;
      }
      push(r);
      return 1;
    });
  }

  Object? toDart(int idx, [int depth = 0]) {
    switch (_ls.type(idx)) {
      case LuaType.luaNone:
      case LuaType.luaNil:
        return null;
      case LuaType.luaBoolean:
        return _ls.toBoolean(idx);
      case LuaType.luaNumber:
        return _ls.isInteger(idx) ? _ls.toInteger(idx) : _ls.toNumber(idx);
      case LuaType.luaString:
        return _ls.toStr(idx);
      case LuaType.luaTable:
        if (depth > 32) throw ScriptError('table nesting too deep (cycle?)');
        return _tableToDart(_ls.absIndex(idx), depth);
      case LuaType.luaFunction:
        _ls.pushValue(idx);
        return _refTop();
      case LuaType.luaUserdata:
      case LuaType.luaLightUserdata:
        final ud = _ls.toUserdata<HostObject>(idx);
        return ud?.data;
      default:
        return null;
    }
  }

  Object _tableToDart(int t, int depth) {
    final len = _ls.rawLen(t);
    final map = <Object?, Object?>{};
    var allSeq = true;
    _ls.pushNil();
    while (_ls.next(t)) {
      final k = toDart(-2, depth + 1);
      final v = toDart(-1, depth + 1);
      if (!(k is int && k >= 1 && k <= len)) allSeq = false;
      map[k] = v;
      _ls.pop(1);
    }
    if (allSeq && len > 0 && map.length == len) {
      return [for (var i = 1; i <= len; i++) map[i]];
    }
    return map;
  }

  _LuaFunction _refTop() {
    final ref = _ls.ref(luaRegistryIndex);
    final f = _LuaFunction(this, ref);
    _refs.add(f);
    return f;
  }

  List<Object?> _call(_LuaFunction f, List<Object?> args) {
    if (_disposed) throw ScriptError('runtime disposed', name);
    final top = _ls.getTop();
    final outermost = _depth == 0;
    if (outermost) {
      _ls.instructionCount = 0;
      _ls.executionDeadlineUs = DateTime.now().microsecondsSinceEpoch +
          executionLimit.inMicroseconds;
    }
    _ls.instructionLimit = instructionLimit;
    _ls.rawGetI(luaRegistryIndex, f.ref);
    for (final a in args) {
      push(a);
    }
    _depth++;
    ThreadStatus st;
    try {
      st = _ls.pCall(args.length, luaMultret, 0);
    } finally {
      _depth--;
    }
    if (st != ThreadStatus.luaOk) {
      final err = toDart(-1);
      _ls.setTop(top);
      final msg = err is String ? err : 'error object: ${_toDisplay(err)}';
      throw ScriptError(msg.replaceFirst('Exception: ', ''), name);
    }
    final n = _ls.getTop() - top;
    final out = [for (var i = top + 1; i <= top + n; i++) toDart(i)];
    _ls.setTop(top);
    return out;
  }

  int _depth = 0;

  void dispose() {
    _disposed = true;
    _refs.clear();
  }
}

class _LuaFunction extends ScriptFunction {
  final LuaRuntime runtime;
  final int ref;
  bool retained = false;
  bool _released = false;
  _LuaFunction(this.runtime, this.ref);

  @override
  List<Object?> callMulti(List<Object?> args) {
    if (_released) throw ScriptError('function was released', runtime.name);
    return runtime._call(this, args);
  }

  @override
  void release() {
    if (_released || runtime._disposed) return;
    _released = true;
    runtime._refs.remove(this);
    runtime._ls.unRef(luaRegistryIndex, ref);
  }
}

/// Marks a function handle as kept by the host so it is not released after
/// the host call returns.
T retain<T extends ScriptFunction>(T f) {
  if (f is _LuaFunction) f.retained = true;
  return f;
}
