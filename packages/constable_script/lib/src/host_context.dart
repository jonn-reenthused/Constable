import 'dart:typed_data';

import 'package:constable_core/constable_core.dart';

abstract class HostTimer {
  void cancel();
}

/// A modal form requested by a plugin. [fields] uses the UI schema.
class DialogRequest {
  final String title;
  final List<Map<String, Object?>> fields;
  final Map<String, Object?> values;
  final String okLabel;
  final void Function(Map<String, Object?>? result) onClose;
  DialogRequest({
    required this.title,
    required this.fields,
    required this.values,
    required this.onClose,
    this.okLabel = 'OK',
  });
}

/// Services the host application provides to the plugin system. The Flutter
/// app and the headless test harness both implement this.
abstract class HostContext {
  Document? get activeDocument;
  List<Document> get documents;
  void openDocument(Document doc);
  void activateDocument(Document doc);
  double get zoom;
  void requestRepaint();
  void notify(String message, {String level = 'info'});
  void showDialog(DialogRequest request);
  HostTimer startTimer(int intervalMs, bool repeat, void Function() onTick);
  /// Lets the user choose a file; calls [onPicked] with its bytes and name,
  /// or with nulls when cancelled.
  void pickFile(List<String> extensions, void Function(Uint8List? bytes, String? name) onPicked);

  /// Lets the user save [bytes], suggesting [name].
  void saveFile(Uint8List bytes, String name);

  Map<String, Object?> loadSettings(String namespace);
  void saveSettings(String namespace, Map<String, Object?> values);
}
