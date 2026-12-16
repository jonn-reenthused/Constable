import 'package:constable_script/constable_script.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';

Future<void> showPluginManager(BuildContext context, AppState app) => showDialog(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: app,
        builder: (ctx, _) => AlertDialog(
          title: Row(children: [
            const Text('Plugins'),
            const Spacer(),
            TextButton.icon(onPressed: app.installPlugin, icon: const Icon(Icons.upload_file), label: const Text('Install…')),
            TextButton.icon(onPressed: app.reloadUserPlugins, icon: const Icon(Icons.refresh), label: const Text('Reload')),
          ]),
          content: SizedBox(
            width: 640,
            height: 520,
            child: Column(children: [
              if (app.storage.hasFolder)
                FutureBuilder<String?>(
                  future: app.storage.folder(),
                  builder: (ctx, s) => s.data == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SelectableText('User plugin folder: ${s.data}',
                              style: Theme.of(ctx).textTheme.bodySmall),
                        ),
                ),
              Expanded(
                child: ListView(children: [
                  for (final p in (app.plugins.packages.toList()..sort((a, b) => a.manifest.name.compareTo(b.manifest.name))))
                    _PluginTile(app: app, package: p),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      ),
    );

class _PluginTile extends StatelessWidget {
  final AppState app;
  final PluginPackage package;
  const _PluginTile({required this.app, required this.package});

  @override
  Widget build(BuildContext context) {
    final m = package.manifest;
    final state = app.plugins.state(m.id);
    final error = app.plugins.error(m.id);
    final scheme = Theme.of(context).colorScheme;
    final contributions = [
      for (final t in m.tools) ('Tool', t.id, t.name),
      for (final c in m.commands) ('Command', c.id, c.name),
      for (final i in m.importers) ('Importer', i.id, i.name),
      for (final e in m.exporters) ('Exporter', e.id, e.name),
      for (final p in m.panels) ('Panel', p.id, p.name),
    ];
    final overridden = app.plugins.allPackages(m.id).length > 1;
    return ExpansionTile(
      leading: Icon(
        switch (state) {
          PluginState.active => Icons.check_circle,
          PluginState.failed || PluginState.incompatible => Icons.error,
          _ => Icons.circle_outlined,
        },
        color: switch (state) {
          PluginState.active => Colors.green,
          PluginState.failed || PluginState.incompatible => scheme.error,
          _ => scheme.outline,
        },
      ),
      title: Text('${m.name}  ${m.version}'),
      subtitle: Text('${m.id} · ${package.source.name}${overridden ? ' (overrides bundled)' : ''}',
          style: Theme.of(context).textTheme.bodySmall),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (package.source == PluginSource.user)
          IconButton(
            tooltip: 'Uninstall',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => app.uninstallPlugin(m.id),
          ),
        Switch(value: app.plugins.isEnabled(m.id), onChanged: (v) => app.plugins.setEnabled(m.id, v)),
      ]),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.description != null) Text(m.description!),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(error, style: TextStyle(color: scheme.error)),
          ),
        const SizedBox(height: 8),
        for (final (kind, id, name) in contributions)
          Text(
            '$kind: $name ($id)${_override(id)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  String _override(String id) {
    final by = app.plugins.overriddenBy(package.id, id);
    return by == null ? '' : ' — overridden by $by';
  }
}

Future<void> showPluginLog(BuildContext context, AppState app) => showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Plugin Log'),
        content: SizedBox(
          width: 700,
          height: 420,
          child: app.plugins.logs.isEmpty
              ? const Center(child: Text('No messages'))
              : ListView(children: [
                  for (final l in app.plugins.logs.reversed)
                    SelectableText(
                      '${l.time.toIso8601String().substring(11, 19)} [${l.level}] ${l.pluginId}: ${l.message}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: l.level == 'error' ? Theme.of(ctx).colorScheme.error : null,
                      ),
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
