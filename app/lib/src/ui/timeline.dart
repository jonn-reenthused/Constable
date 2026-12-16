import 'package:constable_core/constable_core.dart';
import 'package:flutter/material.dart';

import 'raster_cache.dart';

/// Frame strip used by the `timeline` schema widget.
class TimelineStrip extends StatefulWidget {
  final Document document;
  final ValueChanged<int> onSelect;
  final void Function(int from, int to) onMove;
  const TimelineStrip({super.key, required this.document, required this.onSelect, required this.onMove});

  @override
  State<TimelineStrip> createState() => _TimelineStripState();
}

class _TimelineStripState extends State<TimelineStrip> {
  static final RasterCache _thumbs = RasterCache(capacity: 256);
  int _version = 0;

  @override
  void initState() {
    super.initState();
    widget.document.addListener(_onDoc);
    _thumbs.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(TimelineStrip old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document)) {
      old.document.removeListener(_onDoc);
      widget.document.addListener(_onDoc);
    }
  }

  void _onDoc(DocumentChange c) {
    if (c is PixelsChanged || c is StructureChanged || c is HistoryChanged) _version++;
    _rebuild();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.document.removeListener(_onDoc);
    _thumbs.removeListener(_rebuild);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.document;
    final scheme = Theme.of(context).colorScheme;
    const thumb = 48.0;
    return SizedBox(
      height: thumb + 30,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount: d.frames.length,
        onReorderItem: (from, to) {
          if (from != to) widget.onMove(from + 1, to + 1);
        },
        itemBuilder: (ctx, i) {
          final f = d.frames[i];
          final active = i == d.activeFrameIndex;
          final img = _thumbs.get('${identityHashCode(d)}:${f.id}:$_version',
              () => d.composite(frameIndex: i, vectorRasterizer: Kernels.rasterizePath));
          return ReorderableDragStartListener(
            key: ValueKey(f.id),
            index: i,
            child: GestureDetector(
              onTap: () => widget.onSelect(i + 1),
              child: Container(
                width: thumb + 8,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: active ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                  border: Border.all(color: active ? scheme.primary : Colors.transparent, width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Column(children: [
                  Expanded(
                    child: img == null
                        ? const SizedBox.expand()
                        : RawImage(image: img, filterQuality: FilterQuality.none, fit: BoxFit.contain),
                  ),
                  Text('${i + 1} · ${f.duration}ms',
                      overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
