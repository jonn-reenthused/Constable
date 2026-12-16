import 'dart:math' as math;

/// Integer rectangle, [right] and [bottom] exclusive.
class IRect {
  final int left, top, right, bottom;
  const IRect(this.left, this.top, this.right, this.bottom);
  const IRect.ltwh(int l, int t, int w, int h) : this(l, t, l + w, t + h);
  static const empty = IRect(0, 0, 0, 0);

  int get width => right - left;
  int get height => bottom - top;
  bool get isEmpty => right <= left || bottom <= top;

  bool contains(int x, int y) => x >= left && y >= top && x < right && y < bottom;

  IRect intersect(IRect o) {
    final r = IRect(math.max(left, o.left), math.max(top, o.top),
        math.min(right, o.right), math.min(bottom, o.bottom));
    return r.isEmpty ? empty : r;
  }

  IRect union(IRect o) {
    if (isEmpty) return o;
    if (o.isEmpty) return this;
    return IRect(math.min(left, o.left), math.min(top, o.top),
        math.max(right, o.right), math.max(bottom, o.bottom));
  }

  IRect expandToInclude(int x, int y) => isEmpty
      ? IRect(x, y, x + 1, y + 1)
      : IRect(math.min(left, x), math.min(top, y), math.max(right, x + 1),
          math.max(bottom, y + 1));

  @override
  bool operator ==(Object other) =>
      other is IRect &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'IRect($left, $top, $right, $bottom)';
}

class Point2 {
  final double x, y;
  const Point2(this.x, this.y);
  Point2 operator +(Point2 o) => Point2(x + o.x, y + o.y);
  Point2 operator -(Point2 o) => Point2(x - o.x, y - o.y);
  Point2 operator *(double s) => Point2(x * s, y * s);
  @override
  bool operator ==(Object other) => other is Point2 && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => 'Point2($x, $y)';
}
