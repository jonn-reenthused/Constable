import 'package:constable_script/src/lua_runtime.dart';
import 'package:test/test.dart';

/// Regression tests for the patched Lua VM (see third_party/lua_dardo_plus/PATCHES.md).
void main() {
  final cases = <String, Object?>{
    'return 0xFF + 1e2 + 2.5e-1': 355.25,
    r'return #"hello"': 5,
    r'local s = "a\65\0b" return #s': 4,
    r'return ("x"):rep(3, ",")': 'x,x,x',
    r'return string.format("%5.1f|%-3s|%q|%g|%g|%08x", 3.14159, "a", "q\"", 0.0001, 1e20, 255)':
        '  3.1|a  |"q\\""|0.0001|1e+20|000000ff',
    r'return string.gsub("hello world", "(%w+)", "<%1>")': '<hello> <world>',
    r'return string.gsub("$a $b", "%$(%w+)", {a = 1, b = "x"})': '1 x',
    r'return (string.gsub("abc", "%w", function(c) return c:upper() end))': 'ABC',
    r'return string.match("  trim  ", "^%s*(.-)%s*$")': 'trim',
    r'return string.match("[[x]]", "%b[]")': '[[x]]',
    r'return string.match("THE (quick) fox", "%f[%a]%a+")': 'THE',
    r'local t = {} for k, v in string.gmatch("a=1, b=2", "(%w+)=(%w+)") do t[#t+1] = k .. v end return table.concat(t, ";")': 'a1;b2',
    r'return string.find("a.b", ".", 1, true)': 2,
    r'return select(2, string.find("hello", "l+"))': 4,
    r'return string.match("hello", "()ll()")': 3,
    r'local ok, e = pcall(error, {code = 7}) return e.code': 7,
    r'return math.type(2.0 // 1) .. math.type(3)': 'floatinteger',
  };
  for (final e in cases.entries) {
    test(e.key, () {
      final rt = LuaRuntime('t');
      expect(rt.exec(e.key).first, e.value);
    });
  }
}
