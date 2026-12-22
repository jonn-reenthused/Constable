import 'dart:math' as math;

import 'package:constable_script/constable_script.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../document_view.dart';

/// Font choices offered in the text toolbar.
const kTextFonts = ['sans-serif', 'serif', 'monospace'];

/// One styled segment of the text being edited.
class RichTextRun {
  String text;
  String? font;
  double size;
  bool bold;
  bool italic;
  int color;

  RichTextRun(this.text,
      {this.font, this.size = 8, this.bold = false, this.italic = false, this.color = 0xFFFFFFFF});

  bool sameStyle(RichTextRun o) =>
      font == o.font && size == o.size && bold == o.bold && italic == o.italic && color == o.color;

  RichTextRun clone() => RichTextRun(text, font: font, size: size, bold: bold, italic: italic, color: color);

  /// [scale] multiplies the font size for display (canvas zoom) without
  /// touching the stored document-pixel size.
  TextStyle style([double scale = 1]) => TextStyle(
        fontFamily: font,
        fontSize: size * scale,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        color: Color(color),
        height: 1.0,
      );

  static RichTextRun fromMap(TextRun m) => RichTextRun((m['text'] ?? '').toString(),
      font: m['font']?.toString(),
      size: (m['size'] as num?)?.toDouble() ?? 8,
      bold: m['bold'] == true,
      italic: m['italic'] == true,
      color: (m['color'] as num?)?.toInt() ?? 0xFFFFFFFF);

  TextRun toMap() => {
        'text': text,
        'font': ?font,
        'size': size,
        'bold': bold,
        'italic': italic,
        'color': color,
      };
}

/// A [TextEditingController] that keeps text as a list of styled [RichTextRun]s.
/// The plain [text] always equals the concatenated run texts; edits are
/// reconciled into the runs by a prefix/suffix diff, so typing inherits the
/// style at the caret.
class RichTextController extends TextEditingController {
  final List<RichTextRun> runs;
  String _styled;

  /// Multiplies run font sizes when building spans (canvas zoom display).
  double displayScale = 1;

  RichTextController(List<RichTextRun> initial)
      : runs = initial.isEmpty ? [RichTextRun('')] : initial,
        _styled = initial.map((r) => r.text).join() {
    value = TextEditingValue(
        text: _styled, selection: TextSelection.collapsed(offset: _styled.length));
    addListener(_reconcile);
  }

  void _reconcile() {
    final cur = text;
    if (cur == _styled) return;
    final old = _styled;
    var p = 0;
    while (p < old.length && p < cur.length && old.codeUnitAt(p) == cur.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < old.length - p &&
        s < cur.length - p &&
        old.codeUnitAt(old.length - 1 - s) == cur.codeUnitAt(cur.length - 1 - s)) {
      s++;
    }
    _splice(p, old.length - s, cur.substring(p, cur.length - s));
    _styled = cur;
  }

  /// Index of the first run starting at or after [offset]; splits the run
  /// containing [offset] so boundaries align.
  int _splitAt(int offset) {
    var pos = 0;
    for (var i = 0; i < runs.length; i++) {
      final r = runs[i];
      final end = pos + r.text.length;
      if (offset > pos && offset < end) {
        final tail = r.clone()..text = r.text.substring(offset - pos);
        r.text = r.text.substring(0, offset - pos);
        runs.insert(i + 1, tail);
        return i + 1;
      }
      pos = end;
      if (pos == offset) return i + 1;
    }
    return runs.length;
  }

  void _mergeRuns() {
    for (var i = runs.length - 1; i > 0; i--) {
      if (runs[i].sameStyle(runs[i - 1])) {
        runs[i - 1].text += runs[i].text;
        runs.removeAt(i);
      }
    }
    if (runs.isEmpty) runs.add(RichTextRun(''));
  }

  /// Replaces run text in `[start, end)` with [insert], inheriting the
  /// style at the insertion point (a zero-length run at [start] wins, so
  /// caret styling works for the next typed characters).
  void _splice(int start, int end, String insert) {
    _splitAt(start);
    _splitAt(end);
    var pos = 0, first = -1, last = -1;
    for (var i = 0; i < runs.length; i++) {
      if (pos >= start && pos < end) {
        if (first < 0) first = i;
        last = i + 1;
      }
      pos += runs[i].text.length;
    }
    if (first < 0) first = _indexAtOffset(start);
    // Donor: an empty run exactly at the caret (set by collapsed applyStyle),
    // else the run before, else whatever follows.
    var donor = first > 0 ? runs[first - 1] : (runs.isNotEmpty ? runs[first.clamp(0, runs.length - 1)] : RichTextRun(''));
    if (first < runs.length && runs[first].text.isEmpty && _offsetOf(first) == start) {
      donor = runs[first];
      last = last < first + 1 ? first + 1 : last;
    }
    if (first <= last && last > 0) runs.removeRange(first, last);
    if (insert.isNotEmpty) {
      runs.insert(first,
          RichTextRun(insert, font: donor.font, size: donor.size, bold: donor.bold, italic: donor.italic, color: donor.color));
    }
    _mergeRuns();
  }

  int _offsetOf(int index) {
    var pos = 0;
    for (var i = 0; i < index; i++) {
      pos += runs[i].text.length;
    }
    return pos;
  }

  int _indexAtOffset(int offset) {
    var pos = 0;
    for (var i = 0; i < runs.length; i++) {
      if (pos >= offset) return i;
      pos += runs[i].text.length;
    }
    return runs.length;
  }

  /// Applies style attributes to the current selection. A collapsed caret
  /// inserts a zero-length run so subsequently typed text picks the style up.
  void applyStyle({String? font, double? size, bool? bold, bool? italic, int? color}) {
    final sel = selection;
    if (!sel.isValid) return;
    if (sel.isCollapsed) {
      final base = runAt(sel.start);
      _splitAt(sel.start);
      runs.insert(
          _indexAtOffset(sel.start),
          RichTextRun('',
              font: font ?? base.font,
              size: size ?? base.size,
              bold: bold ?? base.bold,
              italic: italic ?? base.italic,
              color: color ?? base.color));
    } else {
      _splitAt(sel.start);
      _splitAt(sel.end);
      var pos = 0;
      for (final r in runs) {
        final end = pos + r.text.length;
        if (end > sel.start && pos < sel.end) {
          if (font != null) r.font = font;
          if (size != null) r.size = size;
          if (bold != null) r.bold = bold;
          if (italic != null) r.italic = italic;
          if (color != null) r.color = color;
        }
        pos = end;
      }
      _mergeRuns();
    }
    notifyListeners();
  }

  /// The run effective at [offset] (for toolbar state).
  RichTextRun runAt(int offset) {
    var pos = 0;
    for (final r in runs) {
      final end = pos + r.text.length;
      if (r.text.isEmpty && pos == offset) return r;
      if (offset >= pos && offset < end) return r;
      pos = end;
    }
    return runs.last;
  }

  @override
  TextSpan buildTextSpan(
      {required BuildContext context, TextStyle? style, required bool withComposing}) {
    return TextSpan(
        style: style,
        children: [for (final r in runs) TextSpan(text: r.text, style: r.style(displayScale))]);
  }
}

/// The canvas overlay for an interactive text-edit session: a draggable,
/// editable rich-text box placed in document space plus a style toolbar.
class TextBoxOverlay extends StatefulWidget {
  final AppState app;
  final DocumentView view;
  const TextBoxOverlay({super.key, required this.app, required this.view});

  @override
  State<TextBoxOverlay> createState() => _TextBoxOverlayState();
}

class _TextBoxOverlayState extends State<TextBoxOverlay> {
  late final RichTextController _ctrl;
  final _focus = FocusNode();

  TextEditRequest get _req => widget.app.textEdit!;

  @override
  void initState() {
    super.initState();
    _ctrl = RichTextController([for (final r in _req.runs) RichTextRun.fromMap(r)]);
    _ctrl.addListener(_onEdit);
  }

  void _onEdit() => setState(() {});

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() => widget.app.finishTextEdit({
        'x': _req.x,
        'y': _req.y,
        'runs': [for (final r in _ctrl.runs) r.toMap()],
      });

  void _cancel() => widget.app.finishTextEdit(null);

  RichTextRun get _current =>
      _ctrl.runAt(_ctrl.selection.isValid ? _ctrl.selection.start.clamp(0, _ctrl.text.length) : 0);

  void _apply({String? font, double? size, bool? bold, bool? italic, int? color}) {
    _ctrl.applyStyle(font: font, size: size, bold: bold, italic: italic, color: color);
    _focus.requestFocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final zoom = view.zoom;
    _ctrl.displayScale = zoom;
    final top = view.pan + Offset(_req.x, _req.y) * zoom;
    const toolbarH = 40.0;

    // Measure the styled text in screen pixels (displayScale already applied).
    final tp = TextPainter(
      text: _ctrl.buildTextSpan(context: context, style: null, withComposing: false),
      textDirection: TextDirection.ltr,
    )..layout();
    const pad = 6.0;
    final boxW = math.max(tp.width + 2 * pad, 64.0);
    final boxH = math.max(tp.height + 2 * pad, 24.0);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _commit,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _commit,
      },
      child: Stack(children: [
        // Outside the box: any tap commits the session.
        Positioned.fill(
            child: GestureDetector(
                onTapDown: (_) => _commit(), behavior: HitTestBehavior.opaque)),
        Positioned(
          left: top.dx,
          top: math.max(4.0, top.dy - toolbarH),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _toolbar(),
            Container(
              width: boxW,
              height: boxH,
              padding: const EdgeInsets.all(pad),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                border: Border.all(color: const Color(0xFF4FC3F7), width: 1.5),
              ),
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                autofocus: true,
                maxLines: null,
                decoration: const InputDecoration.collapsed(hintText: null),
                style: _current.style(zoom),
                cursorColor: Colors.white,
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _toolbar() {
    return Container(
      height: 34,
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E26),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        // Drag handle moves the box (and the committed text position).
        GestureDetector(
          onPanUpdate: (d) => setState(() {
            _req.x += d.delta.dx / widget.view.zoom;
            _req.y += d.delta.dy / widget.view.zoom;
          }),
          child: const MouseRegion(
            cursor: SystemMouseCursors.move,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.drag_indicator, size: 16, color: Colors.white54),
            ),
          ),
        ),
        DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: _current.font ?? 'sans-serif',
            isDense: true,
            dropdownColor: const Color(0xFF2A2A34),
            items: [
              for (final f in kTextFonts)
                DropdownMenuItem(
                    value: f,
                    child: Text(f, style: TextStyle(fontFamily: f, fontSize: 12)))
            ],
            onChanged: (f) => _apply(font: f),
          ),
        ),
        _step(Icons.remove, () => _apply(size: (_current.size - 1).clamp(1.0, 256.0))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child:
              Text('${_current.size.round()}', style: const TextStyle(fontSize: 12)),
        ),
        _step(Icons.add, () => _apply(size: (_current.size + 1).clamp(1.0, 256.0))),
        _toggle(Icons.format_bold, _current.bold, () => _apply(bold: !_current.bold)),
        _toggle(Icons.format_italic, _current.italic, () => _apply(italic: !_current.italic)),
        _colorButton(),
        IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            tooltip: 'Done',
            icon: const Icon(Icons.check, color: Colors.greenAccent),
            onPressed: _commit),
        IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            tooltip: 'Cancel',
            icon: const Icon(Icons.close, color: Colors.white54),
            onPressed: _cancel),
      ]),
    );
  }

  Widget _step(IconData icon, VoidCallback onTap) => InkWell(
      onTap: onTap, child: Padding(padding: const EdgeInsets.all(4), child: Icon(icon, size: 12)));

  Widget _toggle(IconData icon, bool on, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: on ? Colors.white24 : null,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Icon(icon, size: 14, color: on ? Colors.white : Colors.white54),
        ),
      );

  Widget _colorButton() {
    final swatches = <int>{widget.view.doc.primaryColor, ...widget.view.doc.palette.take(24)}.toList();
    return PopupMenuButton<int>(
      tooltip: 'Colour',
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: 40,
          child: Wrap(spacing: 2, runSpacing: 2, children: [
            for (final c in swatches)
              InkWell(
                onTap: () {
                  Navigator.of(context).pop(c);
                },
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Color(c),
                    border: Border.all(color: Colors.white30),
                  ),
                ),
              ),
          ]),
        ),
      ],
      onSelected: (c) => _apply(color: c),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: Color(_current.color),
            border: Border.all(color: Colors.white54),
          ),
        ),
      ),
    );
  }
}
