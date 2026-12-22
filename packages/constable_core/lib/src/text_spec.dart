/// One styled segment of a [TextSpec].
class TextSpanSpec {
  String text;
  String? font;
  double size;
  bool bold;
  bool italic;
  int color;

  TextSpanSpec(this.text,
      {this.font, this.size = 8, this.bold = false, this.italic = false, this.color = 0xFFFFFFFF});

  TextSpanSpec clone() =>
      TextSpanSpec(text, font: font, size: size, bold: bold, italic: italic, color: color);

  Map<String, Object?> toJson() => {
        'text': text,
        if (font != null) 'font': font,
        'size': size,
        'bold': bold,
        'italic': italic,
        'color': color,
      };

  factory TextSpanSpec.fromJson(Map<String, Object?> j) => TextSpanSpec(
        (j['text'] ?? '').toString(),
        font: j['font']?.toString(),
        size: (j['size'] as num?)?.toDouble() ?? 8,
        bold: j['bold'] == true,
        italic: j['italic'] == true,
        color: (j['color'] as num?)?.toInt() ?? 0xFFFFFFFF,
      );
}

/// A text layer's content: positioned styled runs rendered on demand, so the
/// text stays re-editable and renders crisp at any scale.
class TextSpec {
  double x;
  double y;
  final List<TextSpanSpec> runs;

  TextSpec({this.x = 0, this.y = 0, List<TextSpanSpec>? runs}) : runs = runs ?? [];

  String get plainText => runs.map((r) => r.text).join();

  TextSpec clone() => TextSpec(x: x, y: y, runs: [for (final r in runs) r.clone()]);

  Map<String, Object?> toJson() => {
        'x': x,
        'y': y,
        'runs': [for (final r in runs) r.toJson()],
      };

  factory TextSpec.fromJson(Map<String, Object?> j) => TextSpec(
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        runs: [
          for (final r in (j['runs'] as List? ?? const []))
            if (r is Map) TextSpanSpec.fromJson(r.cast())
        ],
      );
}
