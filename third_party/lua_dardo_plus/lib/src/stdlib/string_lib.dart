import 'package:sprintf/sprintf.dart';

import '../api/lua_state.dart';
import '../api/lua_type.dart';
import 'lua_pattern.dart';

class StringLib {
  static final tagPattern =
      RegExp(r'%[ #+-0]?[0-9]*(\.[0-9]+)?[aAcdeEfFgGioqsuxX%]');

  static const Map<String, DartFunction> _strLib = {
    "len": _strLen,
    "rep": _strRep,
    "reverse": _strReverse,
    "lower": _strLower,
    "upper": _strUpper,
    "sub": _strSub,
    "byte": _strByte,
    "char": _strChar,
    "dump": _strDump,
    "format": _strFormat,
    "packsize": _strPackSize,
    "pack": _strPack,
    "unpack": _strUnpack,
    "find": _strFind,
    "match": _strMatch,
    "gsub": _strGsub,
    "gmatch": _strGmatch,
  };

  static int openStringLib(LuaState ls) {
    ls.newLib(_strLib);
    _createMetatable(ls);
    return 1;
  }

  static void _createMetatable(LuaState ls) {
    ls.createTable(0, 1); /* table to be metatable for strings */
    ls.pushString("dummy"); /* dummy string */
    ls.pushValue(-2); /* copy table */
    ls.setMetatable(-2); /* set table as metatable for strings */
    ls.pop(1); /* pop dummy string */
    ls.pushValue(-2); /* get string library */
    ls.setField(-2, "__index"); /* metatable.__index = string */
    ls.pop(1); /* pop metatable */
  }

  /* Basic String Functions */

// string.len (s)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.len
// lua-5.3.4/src/lstrlib.c#str_len()
  static int _strLen(LuaState ls) {
    String s = ls.checkString(1)!;
    ls.pushInteger(s.length);
    return 1;
  }

// string.rep (s, n [, sep])
// http://www.lua.org/manual/5.3/manual.html#pdf-string.rep
// lua-5.3.4/src/lstrlib.c#str_rep()
  static int _strRep(LuaState ls) {
    String? s = ls.checkString(1);
    int n = ls.checkInteger(2)!;
    String? sep = ls.optString(3, "");

    if (n <= 0) {
      ls.pushString("");
    } else if (n == 1) {
      ls.pushString(s);
    } else {
      var a = [];
      for (var i = 0; i < n; i++) {
        a.add(s);
      }

      ls.pushString(a.join(sep!));
    }

    return 1;
  }

// string.reverse (s)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.reverse
// lua-5.3.4/src/lstrlib.c#str_reverse()
  static int _strReverse(LuaState ls) {
    String s = ls.checkString(1)!;

    var strLen = s.length;
    if (strLen > 1) {
      var a = [];
      for (var i = 0; i < strLen; i++) {
        a[i] = s[strLen - 1 - i];
      }
      ls.pushString(a.join());
    }

    return 1;
  }

// string.lower (s)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.lower
// lua-5.3.4/src/lstrlib.c#str_lower()
  static int _strLower(LuaState ls) {
    String s = ls.checkString(1)!;
    ls.pushString(s.toLowerCase());
    return 1;
  }

// string.upper (s)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.upper
// lua-5.3.4/src/lstrlib.c#str_upper()
  static int _strUpper(LuaState ls) {
    String s = ls.checkString(1)!;
    ls.pushString(s.toUpperCase());
    return 1;
  }

// string.sub (s, i [, j])
// http://www.lua.org/manual/5.3/manual.html#pdf-string.sub
// lua-5.3.4/src/lstrlib.c#str_sub()
  static int _strSub(LuaState ls) {
    String s = ls.checkString(1)!;
    var sLen = s.length;
    var i = posRelat(ls.checkInteger(2)!, sLen);
    var j = posRelat(ls.optInteger(3, -1)!, sLen);

    if (i < 1) {
      i = 1;
    }
    if (j > sLen) {
      j = sLen;
    }

    if (i <= j) {
      ls.pushString(s.substring(i - 1, j));
    } else {
      ls.pushString("");
    }

    return 1;
  }

// string.byte (s [, i [, j]])
// http://www.lua.org/manual/5.3/manual.html#pdf-string.byte
// lua-5.3.4/src/lstrlib.c#str_byte()
  static int _strByte(LuaState ls) {
    String s = ls.checkString(1)!;
    var sLen = s.length;
    var i = posRelat(ls.optInteger(2, 1)!, sLen);
    var j = posRelat(ls.optInteger(3, i)!, sLen);

    if (i < 1) {
      i = 1;
    }
    if (j > sLen) {
      j = sLen;
    }

    if (i > j) {
      return 0; /* empty interval; return no values */
    }
//if (j - i >= INT_MAX) { /* arithmetic overflow? */
//  return ls.Error2("string slice too long")
//}

    var n = j - i + 1;
    ls.checkStack2(n, "string slice too long");

    for (var k = 0; k < n; k++) {
      ls.pushInteger(s.codeUnitAt(i + k - 1));
    }
    return n;
  }

// string.char (···)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.char
// lua-5.3.4/src/lstrlib.c#str_char()
  static int _strChar(LuaState ls) {
    var nArgs = ls.getTop();

    // s = make([]byte, nArgs)
    var s = List<int>.filled(nArgs,0);
    for (var i = 1; i <= nArgs; i++) {
      var c = ls.checkInteger(i)!;
      ls.argCheck((c & 0xff) == c, i, "value out of range");
      s[i - 1] = c;
    }

    ls.pushString(String.fromCharCodes(s));
    return 1;
  }

// string.dump (function [, strip])
// http://www.lua.org/manual/5.3/manual.html#pdf-string.dump
// lua-5.3.4/src/lstrlib.c#str_dump()
  static int _strDump(LuaState ls) {
    throw Exception("todo: strDump!");
  }

/* PACK/UNPACK */

// string.packsize (fmt)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.packsize
  static int _strPackSize(LuaState ls) {
    var fmt = ls.checkString(1);
    if (fmt == "j") {
      ls.pushInteger(8); // todo
    } else {
      throw Exception("todo: strPackSize!");
    }
    return 1;
  }

// string.pack (fmt, v1, v2, ···)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.pack
  static int _strPack(LuaState ls) {
    throw Exception("todo: strPack!");
  }

// string.unpack (fmt, s [, pos])
// http://www.lua.org/manual/5.3/manual.html#pdf-string.unpack
  static int _strUnpack(LuaState ls) {
    throw Exception("todo: strUnpack!");
  }

/* STRING FORMAT */

// string.format (formatstring, ···)
// http://www.lua.org/manual/5.3/manual.html#pdf-string.format
  static int _strFormat(LuaState ls) {
    var fmtStr = ls.checkString(1)!;
    if (fmtStr.length <= 1 || fmtStr.indexOf('%') < 0) {
      ls.pushString(fmtStr);
      return 1;
    }

    var argIdx = 1;
    var arr = parseFmtStr(fmtStr);

    for (var i = 0; i < arr.length; i++) {
      if (arr[i]![0] == '%') {
        if (arr[i] == "%%") {
          arr[i] = "%";
        } else {
          argIdx += 1;
          arr[i] = _fmtArg(arr[i]!, ls, argIdx);
        }
      }
    }

    ls.pushString(arr.join());
    return 1;
  }

  static List<String?> parseFmtStr(String fmt) {
    if (fmt == "" || fmt.indexOf('%') < 0) {
      return [fmt];
    }

    var parsed = <String?>[];
    for (;;) {
      if (fmt == "") {
        break;
      }

      var match = tagPattern.firstMatch(fmt);
      if (match == null) {
        parsed.add(fmt);
        break;
      }

      var head = fmt.substring(0, match.start);
      var tag = fmt.substring(match.start, match.end);
      var tail = fmt.substring(match.end);

      if (head != "") {
        parsed.add(head);
      }
      parsed.add(tag);
      fmt = tail;
    }
    return parsed;
  }

  static String? _fmtArg(String tag, LuaState ls, int argIdx) {
    switch (tag[tag.length - 1]) {
      // specifier
      case 'c': // character
        return String.fromCharCode(ls.toInteger(argIdx));
      case 'i':
        tag = tag.substring(0, tag.length - 1) + "d"; // %i -> %d
        return sprintf(tag, [ls.toInteger(argIdx)]);
      case 'd':
      case 'o': // integer, octal
        return sprintf(tag, [ls.toInteger(argIdx)]);
      case 'u': // unsigned integer
        tag = tag.substring(0, tag.length - 1) + "d"; // %u -> %d
        return sprintf(tag, [ls.toInteger(argIdx)]);
      case 'x':
      case 'X': // hex integer
        return sprintf(tag, [ls.toInteger(argIdx)]);
      case 'f': // float
      case 'F':
        return _pad(tag, _fmtFixed(tag, ls.toNumber(argIdx)));
      case 'e':
      case 'E':
        final r = _fmtExp(_precision(tag, 6), ls.toNumber(argIdx));
        return _pad(tag, tag.endsWith('E') ? r.toUpperCase() : r);
      case 'g':
      case 'G':
        final r = _fmtG(tag, ls.toNumber(argIdx));
        return _pad(tag, tag.endsWith('G') ? r.toUpperCase() : r);
      case 'a':
      case 'A':
        return _pad(tag, ls.toNumber(argIdx).toString());
      case 's':
        var str = ls.toString2(argIdx)!;
        final prec = _precision(tag, -1);
        if (prec >= 0 && str.length > prec) str = str.substring(0, prec);
        return _pad(tag, str);
      case 'q':
        return _quote(ls, argIdx);
      default:
        throw Exception("invalid option '$tag' to 'format'");
    }
  }

  static int _precision(String tag, int d) {
    final m = RegExp(r'\.([0-9]*)').firstMatch(tag);
    if (m == null) return d;
    return int.tryParse(m.group(1)!) ?? 0;
  }

  static String _pad(String tag, String s) {
    final m = RegExp(r'^%([-+ #0]*)([0-9]*)').firstMatch(tag)!;
    final flags = m.group(1)!;
    if (flags.contains('+') && !s.startsWith('-') && RegExp(r'^[0-9in]').hasMatch(s)) s = '+$s';
    final width = int.tryParse(m.group(2)!) ?? 0;
    if (s.length >= width) return s;
    if (flags.contains('-')) return s.padRight(width);
    if (flags.contains('0') && RegExp(r'^[-+]?[0-9]').hasMatch(s)) {
      final sign = (s.startsWith('-') || s.startsWith('+')) ? s[0] : '';
      return sign + s.substring(sign.length).padLeft(width - sign.length, '0');
    }
    return s.padLeft(width);
  }

  static String? _special(double v) {
    if (v.isNaN) return 'nan';
    if (v.isInfinite) return v > 0 ? 'inf' : '-inf';
    return null;
  }

  static String _fmtFixed(String tag, double v) =>
      _special(v) ?? v.toStringAsFixed(_precision(tag, 6));

  static String _fmtExp(int prec, double v) {
    final sp = _special(v);
    if (sp != null) return sp;
    final r = v.toStringAsExponential(prec);
    final i = r.indexOf('e');
    var exp = r.substring(i + 1);
    final sign = exp.startsWith('-') ? '-' : '+';
    exp = exp.replaceFirst(RegExp(r'^[-+]'), '').padLeft(2, '0');
    return '${r.substring(0, i)}e$sign$exp';
  }

  static String _fmtG(String tag, double v) {
    final sp = _special(v);
    if (sp != null) return sp;
    var p = _precision(tag, 6);
    if (p == 0) p = 1;
    final x = v == 0 ? 0 : int.parse(v.toStringAsExponential(p - 1).split('e')[1]);
    String r;
    if (p > x && x >= -4) {
      r = v.toStringAsFixed(p - 1 - x);
      if (!tag.contains('#') && r.contains('.')) {
        r = r.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
      }
    } else {
      r = _fmtExp(p - 1, v);
      if (!tag.contains('#')) {
        r = r.replaceFirstMapped(RegExp(r'\.?0+e'), (m) => 'e');
      }
    }
    return r;
  }

  static String _quote(LuaState ls, int argIdx) {
    if (ls.type(argIdx) != LuaType.luaString) {
      return ls.toString2(argIdx)!;
    }
    final s = ls.toStr(argIdx)!;
    final b = StringBuffer('"');
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 34 || c == 92 || c == 10) {
        b.write('\\');
        b.writeCharCode(c);
      } else if (c == 13) {
        b.write(r'\r');
      } else if (c == 0) {
        b.write(r'\0');
      } else if (c < 32 || c == 127) {
        b.write('\\$c');
      } else {
        b.writeCharCode(c);
      }
    }
    b.write('"');
    return b.toString();
  }

/* PATTERN MATCHING */

  static void _pushCapture(LuaState ls, Object c) {
    if (c is int) {
      ls.pushInteger(c);
    } else {
      ls.pushString(c as String);
    }
  }

  static int _guard(LuaState ls, int Function() f) {
    try {
      return f();
    } on LuaPatternException catch (e) {
      return ls.error2(e.message);
    }
  }

  static int _strFind(LuaState ls) => _guard(ls, () => _strFindAux(ls, true));

  static int _strMatch(LuaState ls) => _guard(ls, () => _strFindAux(ls, false));

  static int _strFindAux(LuaState ls, bool find) {
    final s = ls.checkString(1)!;
    final p = ls.checkString(2)!;
    var init = posRelat(ls.optInteger(3, 1)!, s.length);
    if (init < 1) init = 1;
    if (init > s.length + 1) {
      ls.pushNil();
      return 1;
    }
    if (find && (ls.toBoolean(4) || !hasPatternSpecials(p))) {
      final idx = s.indexOf(p, init - 1);
      if (idx >= 0) {
        ls.pushInteger(idx + 1);
        ls.pushInteger(idx + p.length);
        return 2;
      }
    } else {
      final ms = MatchState(s, p);
      final anchor = p.isNotEmpty && p.codeUnitAt(0) == 94;
      final pi = anchor ? 1 : 0;
      var s1 = init - 1;
      do {
        ms.reset();
        final e = ms.doMatch(s1, pi);
        if (e != -1) {
          if (find) {
            ls.pushInteger(s1 + 1);
            ls.pushInteger(e);
            final caps = ms.captures(s1, e, false);
            for (final c in caps) {
              _pushCapture(ls, c);
            }
            return caps.length + 2;
          }
          final caps = ms.captures(s1, e, true);
          for (final c in caps) {
            _pushCapture(ls, c);
          }
          return caps.length;
        }
      } while (s1++ < s.length && !anchor);
    }
    ls.pushNil();
    return 1;
  }

// string.gsub (s, pattern, repl [, n])
  static int _strGsub(LuaState ls) => _guard(ls, () {
        final src = ls.checkString(1)!;
        final p = ls.checkString(2)!;
        final tr = ls.type(3);
        if (!(tr == LuaType.luaNumber ||
            tr == LuaType.luaString ||
            tr == LuaType.luaTable ||
            tr == LuaType.luaFunction)) {
          return ls.argError(3, 'string/function/table expected');
        }
        final maxN = ls.optInteger(4, src.length + 1)!;
        final anchor = p.isNotEmpty && p.codeUnitAt(0) == 94;
        final pi = anchor ? 1 : 0;
        final ms = MatchState(src, p);
        final b = StringBuffer();
        var s = 0;
        var lastMatch = -1;
        var n = 0;
        while (n < maxN) {
          ms.reset();
          final e = ms.doMatch(s, pi);
          if (e != -1 && e != lastMatch) {
            n++;
            _addValue(ls, ms, b, s, e, tr);
            s = lastMatch = e;
          } else if (s < src.length) {
            b.writeCharCode(src.codeUnitAt(s++));
          } else {
            break;
          }
          if (anchor) break;
        }
        if (s < src.length) b.write(src.substring(s));
        ls.pushString(b.toString());
        ls.pushInteger(n);
        return 2;
      });

  static void _addValue(
      LuaState ls, MatchState ms, StringBuffer b, int s, int e, LuaType tr) {
    if (tr == LuaType.luaNumber || tr == LuaType.luaString) {
      final repl = ls.toStr(3)!;
      for (var i = 0; i < repl.length; i++) {
        final c = repl.codeUnitAt(i);
        if (c != 37) {
          b.writeCharCode(c);
          continue;
        }
        i++;
        final d = i < repl.length ? repl.codeUnitAt(i) : 0;
        if (d == 37) {
          b.write('%');
        } else if (d >= 48 && d <= 57) {
          b.write(d == 48
              ? ms.src.substring(s, e)
              : ms.getCapture(d - 49, s, e).toString());
        } else {
          throw LuaPatternException(
              "invalid use of '%' in replacement string");
        }
      }
      return;
    }
    if (tr == LuaType.luaFunction) {
      ls.pushValue(3);
      final caps = ms.captures(s, e, true);
      for (final c in caps) {
        _pushCapture(ls, c);
      }
      ls.call(caps.length, 1);
    } else {
      _pushCapture(ls, ms.getCapture(0, s, e));
      ls.getTable(3);
    }
    if (!ls.toBoolean(-1)) {
      ls.pop(1);
      b.write(ms.src.substring(s, e));
    } else if (ls.isString(-1)) {
      b.write(ls.toStr(-1));
      ls.pop(1);
    } else {
      final t = ls.typeName2(-1);
      ls.pop(1);
      throw LuaPatternException('invalid replacement value (a $t)');
    }
  }

// string.gmatch (s, pattern)
  static int _strGmatch(LuaState ls) {
    final s = ls.checkString(1)!;
    final p = ls.checkString(2)!;
    final ms = MatchState(s, p);
    var pos = 0;
    var lastMatch = -1;
    ls.pushDartFunction((LuaState ls) => _guard(ls, () {
          for (var src = pos; src <= s.length; src++) {
            ms.reset();
            final e = ms.doMatch(src, 0);
            if (e != -1 && e != lastMatch) {
              pos = lastMatch = e;
              final caps = ms.captures(src, e, true);
              for (final c in caps) {
                _pushCapture(ls, c);
              }
              return caps.length;
            }
          }
          pos = s.length + 1;
          return 0;
        }));
    return 1;
  }

/* helper */

/* translate a relative string position: negative means back from end */
  static int posRelat(int pos, int len) {
    if (pos >= 0) {
      return pos;
    } else if (-pos > len) {
      return 0;
    } else {
      return len + pos + 1;
    }
  }
}
