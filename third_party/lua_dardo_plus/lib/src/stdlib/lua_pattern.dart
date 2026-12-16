// Port of the Lua 5.3 pattern matcher (lstrlib.c) to Dart.

const int _maxCaptures = 32;
const int capUnfinished = -1;
const int capPosition = -2;
const int _maxDepth = 200;

const int _esc = 37; // %
const String _specials = r'^$*+?.([%-';

class LuaPatternException implements Exception {
  final String message;
  LuaPatternException(this.message);
  @override
  String toString() => message;
}

bool hasPatternSpecials(String p) {
  for (var i = 0; i < p.length; i++) {
    if (_specials.contains(p[i])) return true;
  }
  return false;
}

bool _isAlpha(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
bool _isDigit(int c) => c >= 48 && c <= 57;
bool _isLower(int c) => c >= 97 && c <= 122;
bool _isUpper(int c) => c >= 65 && c <= 90;
bool _isSpace(int c) => c == 32 || (c >= 9 && c <= 13);
bool _isCntrl(int c) => c < 32 || c == 127;
bool _isGraph(int c) => c > 32 && c < 127;
bool _isPunct(int c) => _isGraph(c) && !_isAlpha(c) && !_isDigit(c);
bool _isXDigit(int c) =>
    _isDigit(c) || (c >= 97 && c <= 102) || (c >= 65 && c <= 70);

class MatchState {
  final String src;
  final String pat;
  int level = 0;
  int _depth = 0;
  final List<int> capStart = List<int>.filled(_maxCaptures, 0);
  final List<int> capLen = List<int>.filled(_maxCaptures, 0);

  MatchState(this.src, this.pat);

  void reset() {
    level = 0;
    _depth = 0;
  }

  int _p(int i) => i < pat.length ? pat.codeUnitAt(i) : 0;

  int classEnd(int p) {
    if (p >= pat.length) throw LuaPatternException('malformed pattern');
    final c = pat.codeUnitAt(p++);
    if (c == _esc) {
      if (p >= pat.length) {
        throw LuaPatternException("malformed pattern (ends with '%')");
      }
      return p + 1;
    }
    if (c == 91) {
      if (_p(p) == 94) p++;
      do {
        if (p >= pat.length) {
          throw LuaPatternException("malformed pattern (missing ']')");
        }
        final cc = pat.codeUnitAt(p++);
        if (cc == _esc && p < pat.length) p++;
      } while (p >= pat.length || pat.codeUnitAt(p) != 93);
      return p + 1;
    }
    return p;
  }

  static bool matchClass(int c, int cl) {
    bool res;
    switch (cl | 0x20) {
      case 97: res = _isAlpha(c); break; // a
      case 99: res = _isCntrl(c); break; // c
      case 100: res = _isDigit(c); break; // d
      case 103: res = _isGraph(c); break; // g
      case 108: res = _isLower(c); break; // l
      case 112: res = _isPunct(c); break; // p
      case 115: res = _isSpace(c); break; // s
      case 117: res = _isUpper(c); break; // u
      case 119: res = _isAlpha(c) || _isDigit(c); break; // w
      case 120: res = _isXDigit(c); break; // x
      default:
        return cl == c;
    }
    return _isUpper(cl) ? !res : res;
  }

  bool matchBracketClass(int c, int p, int ec) {
    var sig = true;
    if (_p(p + 1) == 94) {
      sig = false;
      p++;
    }
    while (++p < ec) {
      final pc = pat.codeUnitAt(p);
      if (pc == _esc) {
        p++;
        if (matchClass(c, _p(p))) return sig;
      } else if (_p(p + 1) == 45 && p + 2 < ec) {
        p += 2;
        if (pat.codeUnitAt(p - 2) <= c && c <= pat.codeUnitAt(p)) return sig;
      } else if (pc == c) {
        return sig;
      }
    }
    return !sig;
  }

  bool singleMatch(int s, int p, int ep) {
    if (s >= src.length) return false;
    final c = src.codeUnitAt(s);
    switch (pat.codeUnitAt(p)) {
      case 46:
        return true;
      case _esc:
        return matchClass(c, _p(p + 1));
      case 91:
        return matchBracketClass(c, p, ep - 1);
      default:
        return pat.codeUnitAt(p) == c;
    }
  }

  /// Returns the end index of the match or -1.
  int doMatch(int s, int p) {
    if (_depth++ > _maxDepth) {
      throw LuaPatternException('pattern too complex');
    }
    try {
      while (true) {
        if (p == pat.length) return s;
        final pc = pat.codeUnitAt(p);
        var isDefault = false;
        switch (pc) {
          case 40: // (
            return _p(p + 1) == 41
                ? _startCapture(s, p + 2, capPosition)
                : _startCapture(s, p + 1, capUnfinished);
          case 41: // )
            return _endCapture(s, p + 1);
          case 36: // $
            if (p + 1 == pat.length) return s == src.length ? s : -1;
            isDefault = true;
            break;
          case _esc:
            final next = _p(p + 1);
            if (next == 98) {
              // %b
              s = _matchBalance(s, p + 2);
              if (s != -1) {
                p += 4;
                continue;
              }
              return -1;
            } else if (next == 102) {
              // %f
              p += 2;
              if (_p(p) != 91) {
                throw LuaPatternException("missing '[' after '%f' in pattern");
              }
              final ep = classEnd(p);
              final prev = s == 0 ? 0 : src.codeUnitAt(s - 1);
              final cur = s < src.length ? src.codeUnitAt(s) : 0;
              if (!matchBracketClass(prev, p, ep - 1) &&
                  matchBracketClass(cur, p, ep - 1)) {
                p = ep;
                continue;
              }
              return -1;
            } else if (_isDigit(next)) {
              s = _matchCapture(s, next);
              if (s != -1) {
                p += 2;
                continue;
              }
              return -1;
            }
            isDefault = true;
            break;
          default:
            isDefault = true;
        }
        if (isDefault) {
          final ep = classEnd(p);
          final epc = _p(ep);
          if (!singleMatch(s, p, ep)) {
            if (epc == 42 || epc == 63 || epc == 45) {
              p = ep + 1;
              continue;
            }
            return -1;
          }
          switch (epc) {
            case 63: // ?
              final res = doMatch(s + 1, ep + 1);
              if (res != -1) return res;
              p = ep + 1;
              continue;
            case 43: // +
              return _maxExpand(s + 1, p, ep);
            case 42: // *
              return _maxExpand(s, p, ep);
            case 45: // -
              return _minExpand(s, p, ep);
            default:
              s++;
              p = ep;
              continue;
          }
        }
      }
    } finally {
      _depth--;
    }
  }

  int _maxExpand(int s, int p, int ep) {
    var i = 0;
    while (singleMatch(s + i, p, ep)) {
      i++;
    }
    while (i >= 0) {
      final res = doMatch(s + i, ep + 1);
      if (res != -1) return res;
      i--;
    }
    return -1;
  }

  int _minExpand(int s, int p, int ep) {
    for (;;) {
      final res = doMatch(s, ep + 1);
      if (res != -1) return res;
      if (singleMatch(s, p, ep)) {
        s++;
      } else {
        return -1;
      }
    }
  }

  int _startCapture(int s, int p, int what) {
    if (level >= _maxCaptures) throw LuaPatternException('too many captures');
    capStart[level] = s;
    capLen[level] = what;
    level++;
    final res = doMatch(s, p);
    if (res == -1) level--;
    return res;
  }

  int _endCapture(int s, int p) {
    final l = _captureToClose();
    capLen[l] = s - capStart[l];
    final res = doMatch(s, p);
    if (res == -1) capLen[l] = capUnfinished;
    return res;
  }

  int _captureToClose() {
    for (var l = level - 1; l >= 0; l--) {
      if (capLen[l] == capUnfinished) return l;
    }
    throw LuaPatternException('invalid pattern capture');
  }

  int _matchBalance(int s, int p) {
    if (p + 1 >= pat.length) {
      throw LuaPatternException("malformed pattern (missing arguments to '%b')");
    }
    if (s >= src.length || src.codeUnitAt(s) != pat.codeUnitAt(p)) return -1;
    final b = pat.codeUnitAt(p);
    final e = pat.codeUnitAt(p + 1);
    var cont = 1;
    while (++s < src.length) {
      final c = src.codeUnitAt(s);
      if (c == e) {
        if (--cont == 0) return s + 1;
      } else if (c == b) {
        cont++;
      }
    }
    return -1;
  }

  int _matchCapture(int s, int l) {
    l -= 49;
    if (l < 0 || l >= level || capLen[l] == capUnfinished) {
      throw LuaPatternException('invalid capture index %${l + 1}');
    }
    final len = capLen[l];
    if (src.length - s >= len &&
        src.substring(capStart[l], capStart[l] + len) ==
            src.substring(s, s + len)) {
      return s + len;
    }
    return -1;
  }

  /// A capture value: [String] or [int] (position capture, 1-based).
  Object getCapture(int i, int s, int e) {
    if (i >= level) {
      if (i == 0) return src.substring(s, e);
      throw LuaPatternException('invalid capture index %${i + 1}');
    }
    final l = capLen[i];
    if (l == capUnfinished) throw LuaPatternException('unfinished capture');
    if (l == capPosition) return capStart[i] + 1;
    return src.substring(capStart[i], capStart[i] + l);
  }

  List<Object> captures(int s, int e, bool wholeIfNone) {
    final n = (level == 0 && wholeIfNone) ? 1 : level;
    return [for (var i = 0; i < n; i++) getCapture(i, s, e)];
  }
}
