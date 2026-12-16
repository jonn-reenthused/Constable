import 'package:constable_script/src/lua_runtime.dart';
import 'package:constable_script/src/script_value.dart';
import 'package:test/test.dart';

void main() {
  late LuaRuntime rt;
  setUp(() => rt = LuaRuntime('test'));

  test('values round trip', () {
    rt.setGlobal('echo', (List<Object?> a) => MultiValue(a));
    final r = rt.exec('return echo(1, 2.5, "s", true, nil, {1,2,3}, {a=1})');
    expect(r.sublist(0, 4), [1, 2.5, 's', true]);
    expect(r[4], isNull);
    expect(r[5], [1, 2, 3]);
    expect(r[6], {'a': 1});
  });

  test('host objects with methods', () {
    rt.registerType('counter', {
      'inc': (a) {
        final c = a.obj<List<int>>(0, 'counter');
        c[0] += a.int_(1, 'n', 1);
        return c[0];
      },
    });
    rt.setGlobal('newCounter', (a) => HostObject('counter', [0]));
    expect(rt.exec('local c = newCounter(); c:inc(); return c:inc(5)'), [6]);
  });

  test('callbacks retained and called from Dart', () {
    ScriptFunction? saved;
    rt.setGlobal('register', (List<Object?> a) {
      saved = retain(a.fn(0, 'cb'));
      return null;
    });
    rt.exec('local n = 10; register(function(x) n = n + x; return n end)');
    expect(saved!.call([5]), 15);
    expect(saved!.call([1]), 16);
  });

  test('host errors become Lua errors catchable by pcall', () {
    rt.setGlobal('fail', (List<Object?> a) => throw ScriptError('nope 100%'));
    expect(rt.exec('local ok, e = pcall(fail); return ok, e'), [false, contains('nope 100%')]);
    expect(() => rt.exec('fail()'), throwsA(isA<ScriptError>()));
  });

  test('sandbox removes dangerous globals', () {
    expect(rt.exec('return os.execute, os.remove, io, dofile, loadfile, string.dump, os.time ~= nil'),
        [null, null, null, null, null, null, true]);
  });

  test('instruction limit stops infinite loops', () {
    rt.instructionLimit = 100000;
    expect(() => rt.exec('while true do end'), throwsA(isA<ScriptError>()));
    expect(rt.exec('return 1 + 1'), [2]);
  });

  test('require loads plugin modules', () {
    rt.moduleLoader = (name) => name == 'util' ? 'local M = {} function M.twice(x) return x*2 end return M' : null;
    rt.registerModule('constable', {'version': '1.0'});
    expect(rt.exec('return require("util").twice(21), require("constable").version'), [42, '1.0']);
    expect(() => rt.exec('require("missing")'), throwsA(isA<ScriptError>()));
  });

  test('print routes to host', () {
    final out = <String>[];
    rt.onPrint = out.add;
    rt.exec('print("a", 1, 2.0, nil)');
    expect(out, ['a\t1\t2.0\tnil']);
  });

  test('syntax errors are reported', () {
    expect(() => rt.exec('local = 1'), throwsA(isA<ScriptError>()));
  });

  test('binary strings survive', () {
    rt.setGlobal('bytes', (List<Object?> a) => ByteString.toBytes(a.str(0, 's')).toList());
    expect(rt.exec(r'return bytes(string.char(0, 200, 255))'), [[0, 200, 255]]);
  });
}
