/// Minimal semantic version parsing and range matching (^, ~, >=, >, <=, <, =, x).
class SemVer implements Comparable<SemVer> {
  final int major, minor, patch;
  const SemVer(this.major, this.minor, this.patch);

  static SemVer? tryParse(String s) {
    final m = RegExp(r'^v?(\d+)(?:\.(\d+))?(?:\.(\d+))?').firstMatch(s.trim());
    if (m == null) return null;
    return SemVer(int.parse(m.group(1)!), int.tryParse(m.group(2) ?? '0') ?? 0,
        int.tryParse(m.group(3) ?? '0') ?? 0);
  }

  @override
  int compareTo(SemVer o) => major != o.major
      ? major - o.major
      : minor != o.minor
          ? minor - o.minor
          : patch - o.patch;

  bool operator >=(SemVer o) => compareTo(o) >= 0;
  bool operator <(SemVer o) => compareTo(o) < 0;

  @override
  String toString() => '$major.$minor.$patch';

  /// Whether this version satisfies [range]. Space-separated comparators are
  /// ANDed, `||` separates alternatives.
  bool satisfies(String range) {
    for (final alt in range.split('||')) {
      final parts = alt.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
      if (parts.isEmpty || parts.every(_matches)) return true;
    }
    return false;
  }

  bool _matches(String c) {
    if (c == '*' || c == 'x') return true;
    if (c.startsWith('^')) {
      final v = tryParse(c.substring(1));
      if (v == null) return false;
      final upper = v.major > 0
          ? SemVer(v.major + 1, 0, 0)
          : v.minor > 0
              ? SemVer(0, v.minor + 1, 0)
              : SemVer(0, 0, v.patch + 1);
      return this >= v && this < upper;
    }
    if (c.startsWith('~')) {
      final v = tryParse(c.substring(1));
      if (v == null) return false;
      return this >= v && this < SemVer(v.major, v.minor + 1, 0);
    }
    for (final op in ['>=', '<=', '>', '<', '=']) {
      if (c.startsWith(op)) {
        final v = tryParse(c.substring(op.length));
        if (v == null) return false;
        final cmp = compareTo(v);
        return switch (op) {
          '>=' => cmp >= 0,
          '<=' => cmp <= 0,
          '>' => cmp > 0,
          '<' => cmp < 0,
          _ => cmp == 0,
        };
      }
    }
    final x = RegExp(r'^(\d+)(?:\.(\d+|x))?(?:\.(\d+|x))?$').firstMatch(c);
    if (x == null) return false;
    if (int.parse(x.group(1)!) != major) return false;
    final mi = x.group(2);
    if (mi != null && mi != 'x' && int.parse(mi) != minor) return false;
    final pa = x.group(3);
    if (pa != null && pa != 'x' && int.parse(pa) != patch) return false;
    return true;
  }
}
