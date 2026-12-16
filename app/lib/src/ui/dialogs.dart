import 'package:constable_script/constable_script.dart';
import 'package:flutter/material.dart';

import 'schema_form.dart';

Future<bool> confirm(BuildContext context, String title, String message, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Shows a schema-described form. Returns the values, or null if cancelled.
Future<Map<String, Object?>?> showSchemaForm(
  BuildContext context, {
  required String title,
  required List<Map<String, Object?>> fields,
  Map<String, Object?> values = const {},
  String okLabel = 'OK',
}) {
  final current = <String, Object?>{
    for (final f in fields)
      if (f['id'] != null && f.containsKey('default')) f['id'] as String: f['default'],
    ...values,
  };
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SchemaForm(
              fields: fields,
              values: current,
              onChanged: (id, v) => setState(() => current[id] = v),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, current), child: Text(okLabel)),
        ],
      ),
    ),
  );
}

void showSchemaDialog(BuildContext context, DialogRequest r) async {
  final result = await showSchemaForm(context, title: r.title, fields: r.fields, values: r.values, okLabel: r.okLabel);
  r.onClose(result);
}

Future<String?> promptText(BuildContext context, String title, String initial) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
      ],
    ),
  );
}
