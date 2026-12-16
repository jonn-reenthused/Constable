import 'geometry.dart';

/// A bezier anchor. Handles are absolute positions; when equal to the anchor
/// the segment side is straight.
class PathNode {
  double x, y;
  double inX, inY, outX, outY;

  PathNode(this.x, this.y, {double? inX, double? inY, double? outX, double? outY})
      : inX = inX ?? x,
        inY = inY ?? y,
        outX = outX ?? x,
        outY = outY ?? y;

  PathNode clone() => PathNode(x, y, inX: inX, inY: inY, outX: outX, outY: outY);

  Map<String, Object?> toJson() =>
      {'x': x, 'y': y, 'inX': inX, 'inY': inY, 'outX': outX, 'outY': outY};

  factory PathNode.fromJson(Map<String, Object?> j) {
    double d(String k, double fallback) => (j[k] as num?)?.toDouble() ?? fallback;
    final x = d('x', 0), y = d('y', 0);
    return PathNode(x, y,
        inX: d('inX', x), inY: d('inY', y), outX: d('outX', x), outY: d('outY', y));
  }
}

class VectorPath {
  final String id;
  final List<PathNode> nodes;
  bool closed;
  int? strokeColor;
  int? fillColor;
  int strokeWidth;

  VectorPath({
    required this.id,
    List<PathNode>? nodes,
    this.closed = false,
    this.strokeColor = 0xFF000000,
    this.fillColor,
    this.strokeWidth = 1,
  }) : nodes = nodes ?? [];

  VectorPath clone() => VectorPath(
        id: id,
        nodes: [for (final n in nodes) n.clone()],
        closed: closed,
        strokeColor: strokeColor,
        fillColor: fillColor,
        strokeWidth: strokeWidth,
      );

  /// Flattens the path to a polyline. Curves are subdivided adaptively.
  List<Point2> flatten({double tolerance = 0.25}) {
    final out = <Point2>[];
    if (nodes.isEmpty) return out;
    out.add(Point2(nodes.first.x, nodes.first.y));
    final segs = closed ? nodes.length : nodes.length - 1;
    for (var i = 0; i < segs; i++) {
      final a = nodes[i], b = nodes[(i + 1) % nodes.length];
      flattenCubic(Point2(a.x, a.y), Point2(a.outX, a.outY), Point2(b.inX, b.inY),
          Point2(b.x, b.y), out, tolerance);
    }
    return out;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'closed': closed,
        'strokeColor': strokeColor,
        'fillColor': fillColor,
        'strokeWidth': strokeWidth,
        'nodes': [for (final n in nodes) n.toJson()],
      };

  factory VectorPath.fromJson(Map<String, Object?> j) => VectorPath(
        id: j['id'] as String,
        closed: j['closed'] as bool? ?? false,
        strokeColor: j['strokeColor'] as int?,
        fillColor: j['fillColor'] as int?,
        strokeWidth: j['strokeWidth'] as int? ?? 1,
        nodes: [
          for (final n in (j['nodes'] as List? ?? const []))
            PathNode.fromJson((n as Map).cast<String, Object?>())
        ],
      );
}

/// Appends points of a cubic bezier (excluding [p0]) to [out].
void flattenCubic(Point2 p0, Point2 p1, Point2 p2, Point2 p3, List<Point2> out,
    [double tolerance = 0.25]) {
  final straight = p0 == p1 && p2 == p3;
  if (straight) {
    out.add(p3);
    return;
  }
  final dd = (p0 - p1).x.abs() + (p0 - p1).y.abs() + (p1 - p2).x.abs() +
      (p1 - p2).y.abs() + (p2 - p3).x.abs() + (p2 - p3).y.abs();
  final steps = (dd / (tolerance * 4)).ceil().clamp(1, 512);
  for (var i = 1; i <= steps; i++) {
    final t = i / steps, mt = 1 - t;
    final a = mt * mt * mt, b = 3 * mt * mt * t, c = 3 * mt * t * t, d = t * t * t;
    out.add(Point2(a * p0.x + b * p1.x + c * p2.x + d * p3.x,
        a * p0.y + b * p1.y + c * p2.y + d * p3.y));
  }
}
