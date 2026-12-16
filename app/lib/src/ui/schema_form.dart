import 'dart:math' as math;

import 'package:constable_core/constable_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icons.dart';
import 'timeline.dart';

typedef SchemaChanged = void Function(String id, Object? value);

Color argb(int c) => Color(c & 0xFFFFFFFF);
int fromColor(Color c) => c.toARGB32();

/// Renders a declarative plugin UI schema with Flutter widgets.
class SchemaForm extends StatelessWidget {
  final List<Map<String, Object?>> fields;
  final Map<String, Object?> values;
  final SchemaChanged onChanged;
  final SchemaChanged? onAction;
  final bool horizontal;
  final Document? document;

  const SchemaForm({
    super.key,
    required this.fields,
    this.values = const {},
    required this.onChanged,
    this.onAction,
    this.horizontal = false,
    this.document,
  });

  @override
  Widget build(BuildContext context) {
    final children = [for (final f in fields) _field(context, f)];
    if (horizontal) {
      return Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [for (final c in children) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: c)],
    );
  }

  Object? _value(Map<String, Object?> f) {
    final id = f['id'] as String?;
    if (f.containsKey('value')) return f['value'];
    if (id != null && values.containsKey(id)) return values[id];
    return f['default'];
  }

  static List<({Object? value, String label})> _options(Map<String, Object?> f) => [
        for (final o in (f['options'] as List? ?? const []))
          o is Map ? (value: o['value'], label: '${o['label'] ?? o['value']}') : (value: o, label: '$o')
      ];

  Widget _labelled(BuildContext context, String? label, Widget child) {
    if (label == null || label.isEmpty) return child;
    final style = Theme.of(context).textTheme.bodySmall;
    if (horizontal) {
      return Row(mainAxisSize: MainAxisSize.min, children: [Text(label, style: style), const SizedBox(width: 6), child]);
    }
    return Row(children: [
      SizedBox(width: 150, child: Text(label, style: style)),
      Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
    ]);
  }

  Widget _field(BuildContext context, Map<String, Object?> f) {
    final id = f['id'] as String? ?? '';
    final label = f['label'] as String?;
    final v = _value(f);
    switch (f['type']) {
      case 'label':
        return Text('${f['text'] ?? label ?? ''}', style: Theme.of(context).textTheme.bodySmall);
      case 'separator':
        return horizontal
            ? const SizedBox(height: 24, child: VerticalDivider(width: 8))
            : const Divider(height: 8);
      case 'slider':
        final min = (f['min'] as num? ?? 0).toDouble(), max = (f['max'] as num? ?? 100).toDouble();
        final isInt = f['min'] is! double && f['max'] is! double && f['step'] is! double;
        final value = ((v as num?)?.toDouble() ?? min).clamp(min, max);
        return _labelled(
          context,
          label,
          SizedBox(
            width: (f['width'] as num?)?.toDouble() ?? (horizontal ? 160 : 260),
            child: Row(children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    overlayShape: SliderComponentShape.noOverlay,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  ),
                  child: Slider(
                    value: value,
                    min: min,
                    max: max,
                    divisions: isInt && max > min ? (max - min).round() : null,
                    onChanged: (x) => onChanged(id, isInt ? x.round() : x),
                  ),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text('${isInt ? value.round() : value.toStringAsFixed(2)}${f['suffix'] ?? ''}',
                    textAlign: TextAlign.right, style: Theme.of(context).textTheme.bodySmall),
              ),
            ]),
          ),
        );
      case 'number':
        return _labelled(
          context,
          label,
          NumberField(
            key: ValueKey(id),
            value: (v as num?) ?? 0,
            min: f['min'] as num?,
            max: f['max'] as num?,
            width: (f['width'] as num?)?.toDouble() ?? 80,
            suffix: f['suffix'] as String?,
            onChanged: (x) => onChanged(id, x),
          ),
        );
      case 'toggle':
        final checked = v == true;
        final box = Checkbox(
          value: checked,
          visualDensity: VisualDensity.compact,
          onChanged: (x) => onChanged(id, x ?? false),
        );
        if (label == null) return box;
        return InkWell(
          onTap: () => onChanged(id, !checked),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            box,
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(width: 4),
          ]),
        );
      case 'dropdown':
        final opts = _options(f);
        final selected = opts.any((o) => o.value == v) ? v : (opts.isEmpty ? null : opts.first.value);
        return _labelled(
          context,
          label,
          DropdownButton<Object?>(
            value: selected,
            isDense: true,
            isExpanded: !horizontal,
            focusColor: Colors.transparent,
            items: [
              for (final o in opts)
                DropdownMenuItem(
                  value: o.value,
                  child:
                      Text(o.label, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium),
                ),
            ],
            onChanged: (x) => onChanged(id, x),
          ),
        );
      case 'color':
        final c = (v as int?) ?? 0xFF000000;
        return _labelled(
          context,
          label,
          InkWell(
            onTap: () async {
              final picked = await showColorPicker(context, c);
              if (picked != null) onChanged(id, picked);
            },
            child: ColorSwatchBox(color: c, size: 22),
          ),
        );
      case 'text':
        return _labelled(
          context,
          label,
          SizedBox(
            width: (f['width'] as num?)?.toDouble() ?? 200,
            child: TextFormField(
              key: ValueKey(id),
              initialValue: '${v ?? ''}',
              decoration: const InputDecoration(isDense: true),
              onChanged: (x) => onChanged(id, x),
            ),
          ),
        );
      case 'button':
        final icon = f['icon'] as String?;
        final tooltip = f['tooltip'] as String? ?? label;
        if (icon != null && label == null) {
          return IconButton(
            icon: Icon(iconFor(icon), size: 18),
            tooltip: tooltip,
            visualDensity: VisualDensity.compact,
            onPressed: () => onAction?.call(id, f['value']),
          );
        }
        return OutlinedButton.icon(
          icon: icon == null ? const SizedBox.shrink() : Icon(iconFor(icon), size: 16),
          label: Text(label ?? id),
          onPressed: () => onAction?.call(id, f['value']),
        );
      case 'group':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (label != null) Text(label, style: Theme.of(context).textTheme.titleSmall),
          SchemaForm(
            fields: _children(f),
            values: values,
            onChanged: onChanged,
            onAction: onAction,
            horizontal: horizontal,
            document: document,
          ),
        ]);
      case 'row':
        return SchemaForm(
          fields: _children(f),
          values: values,
          onChanged: onChanged,
          onAction: onAction,
          horizontal: true,
          document: document,
        );
      case 'timeline':
        if (document == null) return const SizedBox.shrink();
        return TimelineStrip(
          document: document!,
          onSelect: (i) => onAction?.call(id, i),
          onMove: (from, to) => onChanged(id, {'from': from, 'to': to}),
        );
      case 'swatches':
        final colors = (f['colors'] as List? ?? const []).whereType<int>().toList();
        final selected = f['selected'];
        final box = f['size'] is num ? (f['size'] as num).toDouble() : 16.0;
        return Wrap(spacing: 2, runSpacing: 2, children: [
          for (var i = 0; i < colors.length; i++)
            InkWell(
              onTap: () => onAction?.call(id, {'index': i + 1, 'color': colors[i]}),
              onSecondaryTap: () => onAction?.call(id, {'index': i + 1, 'color': colors[i], 'secondary': true}),
              child: ColorSwatchBox(color: colors[i], size: box, selected: colors[i] == selected),
            ),
        ]);
    }
    return Text('Unknown field type ${f['type']}', style: const TextStyle(color: Colors.redAccent));
  }

  static List<Map<String, Object?>> _children(Map<String, Object?> f) => [
        for (final c in (f['children'] as List? ?? const []))
          if (c is Map) c.cast<String, Object?>()
      ];
}

class NumberField extends StatefulWidget {
  final num value;
  final num? min, max;
  final double width;
  final String? suffix;
  final ValueChanged<num> onChanged;
  const NumberField({
    super.key,
    required this.value,
    this.min,
    this.max,
    this.width = 80,
    this.suffix,
    required this.onChanged,
  });

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final TextEditingController _c = TextEditingController(text: _fmt(widget.value));
  final FocusNode _focus = FocusNode();

  static String _fmt(num v) => v is double && v != v.roundToDouble() ? v.toString() : v.round().toString();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  void _commit() {
    final parsed = num.tryParse(_c.text.trim());
    if (parsed == null) {
      _c.text = _fmt(widget.value);
      return;
    }
    num v = parsed;
    if (widget.min != null && v < widget.min!) v = widget.min!;
    if (widget.max != null && v > widget.max!) v = widget.max!;
    if (v == v.roundToDouble()) v = v.round();
    _c.text = _fmt(v);
    if (v != widget.value) widget.onChanged(v);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        child: TextField(
          controller: _c,
          focusNode: _focus,
          style: Theme.of(context).textTheme.bodyMedium,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]'))],
          decoration: InputDecoration(isDense: true, suffixText: widget.suffix),
          onSubmitted: (_) => _commit(),
        ),
      );
}

class ColorSwatchBox extends StatelessWidget {
  final int color;
  final double size;
  final bool selected;
  const ColorSwatchBox({super.key, required this.color, this.size = 20, this.selected = false});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? Theme.of(context).colorScheme.primary : Colors.black54,
            width: selected ? 2 : 1,
          ),
        ),
        child: CustomPaint(painter: _CheckerSwatch(color)),
      );
}

class _CheckerSwatch extends CustomPainter {
  final int color;
  _CheckerSwatch(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (color >>> 24 != 255) {
      final s = math.max(3.0, size.width / 4);
      final light = Paint()..color = const Color(0xFFDDDDDD);
      final dark = Paint()..color = const Color(0xFF999999);
      for (var y = 0.0; y < size.height; y += s) {
        for (var x = 0.0; x < size.width; x += s) {
          canvas.drawRect(Rect.fromLTWH(x, y, s, s), ((x / s).floor() + (y / s).floor()).isEven ? light : dark);
        }
      }
    }
    canvas.drawRect(Offset.zero & size, Paint()..color = argb(color));
  }

  @override
  bool shouldRepaint(_CheckerSwatch old) => old.color != color;
}

/// HSV colour picker with alpha and hex entry.
Future<int?> showColorPicker(BuildContext context, int initial, {List<int> palette = const []}) {
  var hsv = HSVColor.fromColor(argb(initial));
  final hex = TextEditingController(text: Rgba.toHex(initial).substring(1));
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      final current = fromColor(hsv.toColor());
      void set(HSVColor c) => setState(() {
            hsv = c;
            hex.text = Rgba.toHex(fromColor(c.toColor())).substring(1);
          });
      return AlertDialog(
        title: const Text('Colour'),
        content: SizedBox(
          width: 300,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LayoutBuilder(builder: (ctx, box) {
              const h = 180.0;
              void pick(Offset p) => set(hsv
                  .withSaturation((p.dx / box.maxWidth).clamp(0.0, 1.0))
                  .withValue(1 - (p.dy / h).clamp(0.0, 1.0)));
              return GestureDetector(
                onPanDown: (d) => pick(d.localPosition),
                onPanUpdate: (d) => pick(d.localPosition),
                child: CustomPaint(size: Size(box.maxWidth, h), painter: _SvPainter(hsv)),
              );
            }),
            const SizedBox(height: 8),
            _gradientSlider(
              colors: [for (var i = 0; i <= 6; i++) HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor()],
              value: hsv.hue / 360,
              onChanged: (x) => set(hsv.withHue(x * 360)),
            ),
            const SizedBox(height: 8),
            _gradientSlider(
              colors: [hsv.toColor().withAlpha(0), hsv.toColor().withAlpha(255)],
              value: hsv.alpha,
              onChanged: (x) => set(hsv.withAlpha(x)),
            ),
            const SizedBox(height: 8),
            Row(children: [
              ColorSwatchBox(color: current, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: hex,
                  decoration: const InputDecoration(prefixText: '#', labelText: 'AARRGGBB or RRGGBB', isDense: true),
                  onSubmitted: (s) {
                    final c = Rgba.parseHex(s);
                    if (c != null) set(HSVColor.fromColor(argb(c)));
                  },
                ),
              ),
            ]),
            if (palette.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 2, runSpacing: 2, children: [
                for (final c in palette)
                  InkWell(onTap: () => set(HSVColor.fromColor(argb(c))), child: ColorSwatchBox(color: c, size: 16)),
              ]),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, current), child: const Text('OK')),
        ],
      );
    }),
  );
}

Widget _gradientSlider({required List<Color> colors, required double value, required ValueChanged<double> onChanged}) =>
    LayoutBuilder(builder: (ctx, box) {
      void pick(Offset p) => onChanged((p.dx / box.maxWidth).clamp(0.0, 1.0));
      return GestureDetector(
        onPanDown: (d) => pick(d.localPosition),
        onPanUpdate: (d) => pick(d.localPosition),
        child: CustomPaint(size: Size(box.maxWidth, 18), painter: _GradientBar(colors, value)),
      );
    });

class _SvPainter extends CustomPainter {
  final HSVColor hsv;
  _SvPainter(this.hsv);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor());
    canvas.drawRect(r, Paint()..shader = const LinearGradient(colors: [Colors.white, Color(0x00FFFFFF)]).createShader(r));
    canvas.drawRect(
        r,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [
            Colors.black,
            Color(0x00000000),
          ]).createShader(r));
    final p = Offset(hsv.saturation * size.width, (1 - hsv.value) * size.height);
    canvas.drawCircle(p, 6, Paint()..style = PaintingStyle.stroke..color = Colors.white..strokeWidth = 2);
    canvas.drawCircle(p, 7, Paint()..style = PaintingStyle.stroke..color = Colors.black..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_SvPainter old) => old.hsv != hsv;
}

class _GradientBar extends CustomPainter {
  final List<Color> colors;
  final double value;
  _GradientBar(this.colors, this.value);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final s = size.height / 2;
    for (var x = 0.0; x < size.width; x += s) {
      for (var y = 0.0; y < size.height; y += s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s),
            Paint()..color = ((x / s).floor() + (y / s).floor()).isEven ? const Color(0xFFDDDDDD) : const Color(0xFF999999));
      }
    }
    canvas.drawRect(r, Paint()..shader = LinearGradient(colors: colors).createShader(r));
    final x = value * size.width;
    canvas.drawRect(Rect.fromLTWH(x - 2, 0, 4, size.height),
        Paint()..style = PaintingStyle.stroke..color = Colors.white..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_GradientBar old) => true;
}
