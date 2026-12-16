import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import 'dialogs.dart';
import 'icons.dart';
import 'schema_form.dart';
import 'shortcuts.dart';

/// Vertical tool palette built from plugin tool contributions.
class ToolBar extends StatelessWidget {
  final AppState app;
  const ToolBar({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final tools = app.plugins.tools;
    final scheme = Theme.of(context).colorScheme;
    final children = <Widget>[];
    String? group;
    for (final t in tools) {
      if (group != null && t.meta.group != group) children.add(const Divider(height: 8, indent: 8, endIndent: 8));
      group = t.meta.group;
      final active = t.id == app.plugins.activeToolId;
      final shortcut = t.meta.shortcut;
      children.add(Tooltip(
        message: '${t.meta.name}${shortcut == null ? '' : '  (${shortcutLabel(shortcut)})'}',
        waitDuration: const Duration(milliseconds: 400),
        child: IconButton(
          isSelected: active,
          style: IconButton.styleFrom(
            backgroundColor: active ? scheme.primaryContainer : null,
            foregroundColor: active ? scheme.onPrimaryContainer : null,
          ),
          icon: Icon(iconFor(t.meta.icon), size: 20),
          onPressed: () => app.plugins.selectTool(t.id),
        ),
      ));
    }
    return Container(
      width: 48,
      color: scheme.surfaceContainer,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: children),
      ),
    );
  }
}

/// Options of the active tool, rendered from its manifest schema.
class ToolOptionsBar extends StatelessWidget {
  final AppState app;
  const ToolOptionsBar({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final tool = app.plugins.activeTool;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      child: tool == null
          ? const Text('No tool')
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Icon(iconFor(tool.meta.icon), size: 18),
                const SizedBox(width: 6),
                Text(tool.meta.name, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(width: 16),
                SchemaForm(
                  horizontal: true,
                  fields: tool.meta.options,
                  values: app.plugins.toolOptions(tool.id),
                  onChanged: (id, v) => app.plugins.setToolOption(tool.id, id, v),
                ),
              ]),
            ),
    );
  }
}

class LayersPanel extends StatelessWidget {
  final AppState app;
  const LayersPanel({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final doc = app.activeDocument;
    if (doc == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final active = doc.activeLayer!;
    final n = doc.layers.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(context, 'Layers', [
        IconButton(
          tooltip: 'New layer',
          icon: const Icon(Icons.add, size: 18),
          onPressed: () => doc.addLayer(),
        ),
        IconButton(
          tooltip: 'New vector layer',
          icon: const Icon(Icons.timeline, size: 18),
          onPressed: () => doc.addLayer(name: 'Vector ${n + 1}', type: LayerType.vector),
        ),
        IconButton(
          tooltip: 'Duplicate layer',
          icon: const Icon(Icons.copy, size: 16),
          onPressed: () => doc.duplicateLayer(doc.activeLayerIndex),
        ),
        IconButton(
          tooltip: 'Merge down',
          icon: const Icon(Icons.merge_type, size: 18),
          onPressed: doc.activeLayerIndex > 0
              ? () => doc.mergeDown(doc.activeLayerIndex, vectorRasterizer: Kernels.rasterizePath)
              : null,
        ),
        IconButton(
          tooltip: 'Delete layer',
          icon: const Icon(Icons.delete_outline, size: 18),
          onPressed: n > 1 ? () => doc.removeLayer(doc.activeLayerIndex) : null,
        ),
      ]),
      Expanded(
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: n,
          onReorderItem: (from, to) => doc.moveLayer(n - 1 - from, n - 1 - to),
          itemBuilder: (ctx, row) {
            final i = n - 1 - row;
            final l = doc.layers[i];
            final selected = i == doc.activeLayerIndex;
            return ReorderableDragStartListener(
              key: ValueKey(l.id),
              index: row,
              child: Material(
                color: selected ? scheme.secondaryContainer : Colors.transparent,
                child: InkWell(
                  onTap: () => doc.setActiveLayer(i),
                  onDoubleTap: () async {
                    final name = await promptText(context, 'Rename layer', l.name);
                    if (name != null && name.trim().isNotEmpty) doc.updateLayer(i, (l) => l.name = name.trim());
                  },
                  child: SizedBox(
                    height: 32,
                    child: Row(children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: l.visible ? 'Hide' : 'Show',
                        icon: Icon(l.visible ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => doc.updateLayer(i, (l) => l.visible = !l.visible),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: l.locked ? 'Unlock' : 'Lock',
                        icon: Icon(l.locked ? Icons.lock : Icons.lock_open, color: l.locked ? null : scheme.outline),
                        onPressed: () => doc.updateLayer(i, (l) => l.locked = !l.locked),
                      ),
                      if (l.type == LayerType.vector)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(Icons.timeline, size: 14, color: scheme.primary),
                        ),
                      Expanded(child: Text(l.name, overflow: TextOverflow.ellipsis)),
                      if (l.opacity < 255)
                        Text('${(l.opacity * 100 / 255).round()}%', style: Theme.of(context).textTheme.labelSmall),
                      const SizedBox(width: 8),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SchemaForm(
          horizontal: true,
          fields: [
            {'id': 'blend', 'type': 'dropdown', 'label': 'Mode', 'options': [
              for (final m in BlendModes.names) {'value': m, 'label': m},
            ]},
            {'id': 'opacity', 'type': 'slider', 'label': 'Opacity', 'min': 0, 'max': 255, 'width': 140},
          ],
          values: {'opacity': active.opacity, 'blend': active.blendMode},
          onChanged: (id, v) => doc.updateLayer(doc.activeLayerIndex, (l) {
            if (id == 'blend') {
              l.blendMode = v as String;
            } else {
              l.opacity = v as int;
            }
          }),
        ),
      ),
    ]);
  }
}

Widget _header(BuildContext context, String title, List<Widget> actions) => Container(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.only(left: 8),
      height: 34,
      child: Row(children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const Spacer(),
        ...actions.map((a) => SizedBox(width: 32, child: a)),
      ]),
    );

/// A plugin-contributed panel rendered from its schema.
class PluginPanelView extends StatelessWidget {
  final AppState app;
  final PanelInfo panel;
  const PluginPanelView({super.key, required this.app, required this.panel});

  @override
  Widget build(BuildContext context) {
    final fields = app.plugins.buildPanel(panel.id);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: SchemaForm(
        fields: fields,
        document: app.activeDocument,
        onChanged: (id, v) => app.plugins.panelEvent(panel.id, 'onChange', [id, v]),
        onAction: (id, v) => app.plugins.panelEvent(panel.id, 'onAction', [id, v]),
      ),
    );
  }
}

class PanelFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;

  /// When false the child keeps its natural height (for panels embedded in an
  /// unbounded column). Defaults to expanding to fill the frame.
  final bool expand;
  const PanelFrame({super.key, required this.title, required this.child, this.actions = const [], this.expand = true});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, title, actions),
          if (expand) Flexible(child: child) else child,
        ],
      );
}

class StatusBar extends StatelessWidget {
  final AppState app;
  const StatusBar({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final v = app.activeView;
    final style = Theme.of(context).textTheme.labelSmall;
    final c = v?.cursor;
    return Container(
      height: 24,
      color: Theme.of(context).colorScheme.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        if (v != null) ...[
          Text('${v.doc.width} × ${v.doc.height}', style: style),
          const SizedBox(width: 16),
          Text('${(v.zoom * 100).round()}%', style: style),
          const SizedBox(width: 16),
          if (c != null) Text('${c.dx.floor()}, ${c.dy.floor()}', style: style),
          const SizedBox(width: 16),
          Text('Frame ${v.doc.activeFrameIndex + 1}/${v.doc.frames.length}', style: style),
          const SizedBox(width: 16),
          if (v.doc.hasSelection) Text('Selection ${v.doc.selection!.bounds.width}×${v.doc.selection!.bounds.height}', style: style),
        ],
        const Spacer(),
        if (app.plugins.snapEnabled) Text('Snap', style: style),
        const SizedBox(width: 12),
        Text(app.plugins.activeTool?.meta.name ?? '', style: style),
      ]),
    );
  }
}

/// Clickable list of undo/redo states.
class HistoryPanel extends StatelessWidget {
  final AppState app;
  const HistoryPanel({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final doc = app.activeDocument;
    if (doc == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final h = doc.history;
    final undo = h.entryNames;
    final redo = h.redoNames;
    // Rows: original state, each undo entry, then pending redo entries.
    final rows = <(String, int, bool)>[
      ('New document', 0, false),
      for (var i = 0; i < undo.length; i++) (undo[i], i + 1, false),
      for (var i = 0; i < redo.length; i++) (redo[i], undo.length + i + 1, true),
    ];
    final depth = h.depth;
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (ctx, i) {
        final (name, target, isRedo) = rows[i];
        final isCurrent = i == depth; // current state sits after `depth` entries
        return InkWell(
          onTap: () => doc.history.jumpTo(target),
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            color: isCurrent ? scheme.secondaryContainer : null,
            child: Row(children: [
              if (isCurrent) Icon(Icons.play_arrow, size: 14, color: scheme.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: isRedo ? scheme.outline : null)),
              ),
            ]),
          ),
        );
      },
    );
  }
}
