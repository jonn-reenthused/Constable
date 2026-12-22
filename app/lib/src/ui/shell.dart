import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import 'canvas_view.dart';
import 'dialogs.dart';
import 'panels.dart';
import 'plugin_manager_dialog.dart';
import 'schema_form.dart';
import 'shortcuts.dart';

class _Builtin {
  final String label;
  final String? shortcut;
  final VoidCallback? action;
  final List<_Builtin> children;
  const _Builtin(this.label, this.shortcut, this.action, [this.children = const []]);
}

class Shell extends StatefulWidget {
  final AppState app;
  const Shell({super.key, required this.app});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final FocusNode _focus = FocusNode(debugLabel: 'shell');
  bool _space = false;
  bool _bottomOpen = true;

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    app.addListener(_rebuild);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (app.views.isEmpty) app.newDocument(64, 64);
      _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    app.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- actions
  Future<void> _newDocument() async {
    final r = await showSchemaForm(context, title: 'New Image', okLabel: 'Create', fields: const [
      {'id': 'name', 'type': 'text', 'label': 'Name', 'default': 'Untitled'},
      {'id': 'width', 'type': 'number', 'label': 'Width', 'min': 1, 'max': 4096, 'default': 64},
      {'id': 'height', 'type': 'number', 'label': 'Height', 'min': 1, 'max': 4096, 'default': 64},
      {
        'id': 'background',
        'type': 'dropdown',
        'label': 'Background',
        'default': 'transparent',
        'options': [
          {'value': 'transparent', 'label': 'Transparent'},
          {'value': 'white', 'label': 'White'},
          {'value': 'black', 'label': 'Black'},
        ]
      },
    ]);
    if (r == null) return;
    app.newDocument((r['width'] as num).toInt(), (r['height'] as num).toInt(),
        name: '${r['name']}',
        background: switch (r['background']) { 'white' => Rgba.white, 'black' => Rgba.black, _ => null });
  }

  Future<void> _resizeCanvas() async {
    final d = app.activeDocument;
    if (d == null) return;
    final r = await showSchemaForm(context, title: 'Canvas Size', okLabel: 'Resize', values: {
      'width': d.width,
      'height': d.height,
    }, fields: const [
      {'id': 'width', 'type': 'number', 'label': 'Width', 'min': 1, 'max': 8192},
      {'id': 'height', 'type': 'number', 'label': 'Height', 'min': 1, 'max': 8192},
      {
        'id': 'anchor',
        'type': 'dropdown',
        'label': 'Anchor',
        'default': 'center',
        'options': [
          {'value': 'topleft', 'label': 'Top left'},
          {'value': 'top', 'label': 'Top'},
          {'value': 'center', 'label': 'Centre'},
          {'value': 'bottom', 'label': 'Bottom'},
          {'value': 'bottomright', 'label': 'Bottom right'},
        ]
      },
    ]);
    if (r == null) return;
    final w = (r['width'] as num).toInt(), h = (r['height'] as num).toInt();
    final dx = w - d.width, dy = h - d.height;
    final (ox, oy) = switch (r['anchor']) {
      'topleft' => (0, 0),
      'top' => (dx ~/ 2, 0),
      'bottom' => (dx ~/ 2, dy),
      'bottomright' => (dx, dy),
      _ => (dx ~/ 2, dy ~/ 2),
    };
    d.resizeCanvas(w, h, offsetX: ox, offsetY: oy);
    app.activeView?.fitted = false;
  }

  Future<void> _export() async {
    final exporters = app.plugins.exporters;
    if (app.activeDocument == null || exporters.isEmpty) return;
    final saved = app.settings.read('export');
    var id = exporters.any((e) => e.id == saved['exporter']) ? saved['exporter'] as String : exporters.first.id;
    final options = <String, Map<String, Object?>>{};
    Map<String, Object?> opts(String id) => options[id] ??= {
          ...app.plugins.exporterDefaults(id),
          ...((saved['options'] as Map?)?[id] as Map? ?? const {}).cast<String, Object?>(),
        };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
        final info = exporters.firstWhere((e) => e.id == id);
        return AlertDialog(
          title: const Text('Export'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SchemaForm(
                  fields: [
                    {
                      'id': 'format',
                      'type': 'dropdown',
                      'label': 'Format',
                      'options': [
                        for (final e in exporters) {'value': e.id, 'label': '${e.meta.name} (.${e.meta.extensions.first})'}
                      ],
                    }
                  ],
                  values: {'format': id},
                  onChanged: (_, v) => setState(() => id = v as String),
                ),
                const Divider(),
                SchemaForm(
                  fields: info.meta.options,
                  values: opts(id),
                  onChanged: (k, v) => setState(() => opts(id)[k] = v),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Export')),
          ],
        );
      }),
    );
    if (ok != true) return;
    app.settings.write('export', {
      'exporter': id,
      'options': {...(saved['options'] as Map? ?? const {}), id: opts(id)},
    });
    await app.export(id, opts(id));
  }

  void _zoom(double factor) {
    final v = app.activeView;
    if (v == null) return;
    final size = context.size ?? Size.zero;
    final target = factor > 1
        ? (v.zoom < 1 ? v.zoom * 2 : (v.zoom * factor).roundToDouble())
        : (v.zoom <= 1 ? v.zoom / 2 : (v.zoom * factor).floorToDouble().clamp(1, 128).toDouble());
    v.setZoom(target, focus: Offset(size.width / 2, size.height / 2));
  }

  void _about() => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(32),
          child: SizedBox(
            width: 512,
            height: 384,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset('assets/art/about.png', fit: BoxFit.cover),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                      stops: [0.5, 1],
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton(
                    tooltip: 'Close',
                    style: IconButton.styleFrom(backgroundColor: Colors.black45),
                    icon: const Icon(Icons.close, size: 16, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Constable', style: Theme.of(context).textTheme.headlineMedium),
                      Text('0.1.0 · plugin API $hostApiVersion',
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      Text(
                          'A pixel art and vector editor. Every tool and file format is a Lua '
                          'plugin that can be replaced or updated from the Plugins menu.',
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Map<String, List<_Builtin>> get _builtins => {
        'File': [
          _Builtin('New…', 'Mod+N', _newDocument),
          _Builtin('Open…', 'Mod+O', app.openDocumentFiles),
          _Builtin('Open Recent', null, null, [
            for (final e in app.recentFiles) _Builtin(_basename(e.path), null, () => app.openRecent(e.path)),
            if (app.recentFiles.isNotEmpty) _Builtin('Clear Menu', null, app.clearRecent),
          ]),
          _Builtin('Save', 'Mod+S', app.activeDocument == null ? null : () => app.save()),
          _Builtin('Save As…', 'Mod+Shift+S', app.activeDocument == null ? null : () => app.save(saveAs: true)),
          _Builtin('Export…', 'Mod+E', app.activeDocument == null ? null : _export),
          _Builtin('Close', 'Mod+W', app.activeDocument == null ? null : () => app.closeDocument(app.activeIndex)),
        ],
        'Edit': [
          _Builtin('Undo${_histName(app.activeDocument?.history.undoName)}', 'Mod+Z',
              app.activeDocument?.history.canUndo == true ? app.undo : null),
          _Builtin('Redo${_histName(app.activeDocument?.history.redoName)}', isMac ? 'Mod+Shift+Z' : 'Mod+Y',
              app.activeDocument?.history.canRedo == true ? app.redo : null),
          _Builtin('Swap Colours', 'X', app.activeDocument == null ? null : app.swapColors),
        ],
        'Image': [
          _Builtin('Canvas Size…', 'Mod+Alt+C', app.activeDocument == null ? null : _resizeCanvas),
        ],
        'Layer': [
          _Builtin('New Layer', 'Mod+Shift+N', app.activeDocument == null ? null : () => app.activeDocument!.addLayer()),
          _Builtin('Duplicate Layer', null,
              app.activeDocument == null ? null : () => app.activeDocument!.duplicateLayer(app.activeDocument!.activeLayerIndex)),
          _Builtin('Merge Down', 'Mod+Shift+E', app.activeDocument == null
              ? null
              : () => app.activeDocument!.mergeDown(app.activeDocument!.activeLayerIndex, vectorRasterizer: Kernels.rasterizePath)),
          _Builtin('Delete Layer', null,
              app.activeDocument == null ? null : () => app.activeDocument!.removeLayer(app.activeDocument!.activeLayerIndex)),
        ],
        'View': [
          _Builtin('Zoom In', '=', () => _zoom(2)),
          _Builtin('Zoom Out', '-', () => _zoom(0.5)),
          _Builtin('Actual Size', '1', () => app.activeView?.setZoom(1)),
          _Builtin('Fit to Window', '0', () {
            final v = app.activeView;
            if (v != null) v.fitted = false;
            app.requestRepaint();
            setState(() {});
          }),
          _Builtin(_bottomOpen ? 'Hide Bottom Panels' : 'Show Bottom Panels', null, () => setState(() => _bottomOpen = !_bottomOpen)),
        ],
        'Plugins': [
          _Builtin('Manage Plugins…', null, () => showPluginManager(context, app)),
          _Builtin('Install Plugin…', null, app.installPlugin),
          _Builtin('Reload Plugins', 'Mod+Shift+R', app.reloadUserPlugins),
          _Builtin('Plugin Log…', null, () => showPluginLog(context, app)),
        ],
        'Help': [
          _Builtin('About Constable', null, _about),
        ],
      };

  static String _histName(String? n) => n == null ? '' : ' $n';

  static String _basename(String path) => path.split(RegExp(r'[/\\]')).last;

  static const _menuOrder = ['File', 'Edit', 'Select', 'Image', 'Layer', 'Frame', 'View', 'Palette', 'Plugins', 'Help'];

  List<String> get _menus {
    final names = {..._menuOrder, ...app.plugins.commands.map((c) => c.meta.menu).whereType<String>()};
    final extra = names.where((n) => !_menuOrder.contains(n)).toList()..sort();
    return [..._menuOrder.take(_menuOrder.length - 2), ...extra, 'Plugins', 'Help'];
  }

  Widget _menuBar() {
    final builtins = _builtins;
    final commands = app.plugins.commands;
    final hasDoc = app.activeDocument != null;
    Widget item(String label, String? shortcut, VoidCallback? onPressed) => MenuItemButton(
          onPressed: onPressed == null
              ? null
              : () {
                  onPressed();
                  _focus.requestFocus();
                },
          trailingIcon: shortcut == null
              ? null
              : Text(shortcutLabel(shortcut), style: Theme.of(context).textTheme.labelSmall),
          child: Text(label),
        );
    return MenuBar(
      style: const MenuStyle(
        elevation: WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      children: [
        for (final menu in _menus)
          SubmenuButton(
            menuChildren: [
              for (final b in builtins[menu] ?? const <_Builtin>[])
                if (b.children.isNotEmpty)
                  SubmenuButton(
                    menuChildren: [for (final c in b.children) item(c.label, c.shortcut, c.action)],
                    child: Text(b.label),
                  )
                else
                  item(b.label, b.shortcut, b.action),
              if ((builtins[menu]?.isNotEmpty ?? false) && commands.any((c) => c.meta.menu == menu)) const Divider(),
              for (final c in commands.where((c) => c.meta.menu == menu))
                item(
                    c.meta.name,
                    c.meta.shortcut,
                    hasDoc || !c.meta.requiresDocument
                        ? () => app.plugins.runCommand(c.id)
                        : null),
            ],
            child: Text(menu),
          ),
      ],
    );
  }

  // --------------------------------------------------------------- keyboard
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    // The canvas text editor owns the keyboard while a session is open;
    // typed characters must not trigger tool shortcuts or space-pan.
    if (app.textEdit != null) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.space) {
      if (e is KeyDownEvent) _space = true;
      if (e is KeyUpEvent) _space = false;
      setState(() {});
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    final modDown = isMac ? kb.isMetaPressed : kb.isControlPressed;
    final name = keyName(e.logicalKey);
    if (app.activeDocument != null && !modDown) {
      final handled = app.plugins.keyDown(ToolEvent(
        key: name,
        shift: kb.isShiftPressed,
        alt: kb.isAltPressed,
        ctrl: kb.isControlPressed,
        meta: kb.isMetaPressed,
      ));
      if (handled) return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent) return KeyEventResult.ignored;
    for (final list in _builtins.values) {
      for (final b in list) {
        if (b.action != null && KeyShortcut.parse(b.shortcut)?.matches(e) == true) {
          b.action!();
          return KeyEventResult.handled;
        }
      }
    }
    if (!isMac && modDown && name.toUpperCase() == 'Z' && kb.isShiftPressed) {
      app.redo();
      return KeyEventResult.handled;
    }
    for (final c in app.plugins.commands) {
      if ((app.activeDocument != null || !c.meta.requiresDocument) &&
          KeyShortcut.parse(c.meta.shortcut)?.matches(e) == true) {
        app.plugins.runCommand(c.id);
        return KeyEventResult.handled;
      }
    }
    for (final t in app.plugins.tools) {
      if (KeyShortcut.parse(t.meta.shortcut)?.matches(e) == true) {
        app.plugins.selectTool(t.id);
        return KeyEventResult.handled;
      }
    }
    if (name == 'Escape') {
      app.plugins.cancelTool();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ----------------------------------------------------------------- layout
  Widget _tabs() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 34,
      color: scheme.surfaceContainerHigh,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (var i = 0; i < app.views.length; i++)
          InkWell(
            onTap: () => app.activateIndex(i),
            child: Container(
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(
                color: i == app.activeIndex ? scheme.surface : null,
                border: Border(right: BorderSide(color: scheme.outlineVariant)),
              ),
              child: Row(children: [
                Text('${app.views[i].doc.name}${app.views[i].doc.dirty ? ' •' : ''}'),
                IconButton(
                  iconSize: 14,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () => app.closeDocument(i),
                ),
              ]),
            ),
          ),
        IconButton(tooltip: 'New image', icon: const Icon(Icons.add, size: 18), onPressed: _newDocument),
      ]),
    );
  }

  Widget _welcome() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Constable', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 16),
          Wrap(spacing: 12, children: [
            FilledButton.icon(onPressed: _newDocument, icon: const Icon(Icons.add), label: const Text('New image')),
            OutlinedButton.icon(
                onPressed: app.openDocumentFiles, icon: const Icon(Icons.folder_open), label: const Text('Open…')),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final view = app.activeView;
    final panels = app.plugins.panels;
    final bottom = panels.where((p) => p.meta.location == 'bottom').toList();
    final right = panels.where((p) => p.meta.location != 'bottom').toList();
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        body: Column(children: [
          Container(color: scheme.surfaceContainer, child: Row(children: [Expanded(child: _menuBar())])),
          ToolOptionsBar(app: app),
          const Divider(height: 1),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ToolBar(app: app),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(children: [
                  _tabs(),
                  Expanded(
                    child: view == null
                        ? _welcome()
                        : CanvasView(
                            key: ValueKey(view),
                            app: app,
                            view: view,
                            spaceDown: () => _space,
                            onInteract: _focus.requestFocus,
                          ),
                  ),
                  if (view != null && bottom.isNotEmpty && _bottomOpen) ...[
                    const Divider(height: 1),
                    for (final p in bottom)
                      SizedBox(
                        height: 150,
                        child: PanelFrame(
                          title: p.meta.name,
                          actions: [
                            IconButton(
                              tooltip: 'Hide',
                              icon: const Icon(Icons.expand_more, size: 18),
                              onPressed: () => setState(() => _bottomOpen = false),
                            ),
                          ],
                          child: PluginPanelView(
                              key: ValueKey('${p.id}:${app.plugins.panelRevisions[p.id]}'), app: app, panel: p),
                        ),
                      ),
                  ],
                ]),
              ),
              const VerticalDivider(width: 1),
              SizedBox(
                width: 270,
                child: view == null
                    ? const SizedBox.shrink()
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Expanded(child: LayersPanel(app: app)),
                        SizedBox(
                          height: 140,
                          child: PanelFrame(title: 'History', child: HistoryPanel(app: app)),
                        ),
                        for (final p in right)
                          SizedBox(
                            height: 220,
                            child: PanelFrame(
                              title: p.meta.name,
                              child: PluginPanelView(
                                  key: ValueKey('${p.id}:${app.plugins.panelRevisions[p.id]}'), app: app, panel: p),
                            ),
                          ),
                      ]),
              ),
            ]),
          ),
          StatusBar(app: app),
        ]),
      ),
    );
  }
}

/// Used by tests and the web build to detect the platform without dart:io.
bool get isWebBuild => kIsWeb;
