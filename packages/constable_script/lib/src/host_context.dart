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

/// One styled piece of a rich-text run. Attributes may be null, meaning
/// "inherit" (sans-serif / size 8 / regular / white).
typedef TextRun = Map<String, Object?>;

/// An interactive rich-text editing session on the canvas. The host shows
/// a movable, editable text box at ([x], [y]) in document coordinates
/// containing [runs]; [layerIndex] (0-based) optionally identifies a layer
/// to hide while the session is open. [onDone] receives `{x, y, runs}` on
/// commit or null on cancel.
class TextEditRequest {
  double x;
  double y;
  final int? layerIndex;
  final List<TextRun> runs;
  final void Function(Map<String, Object?>? result) onDone;
  TextEditRequest({
    required this.x,
    required this.y,
    required this.runs,
    required this.onDone,
    this.layerIndex,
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

  /// Opens an interactive rich-text editing session; see [TextEditRequest].
  void editRichText(TextEditRequest request);

  /// Rasterizes styled text [runs] into a pixel buffer, or calls [onDone]
  /// with null if the text is empty or cannot be rendered.
  void rasterizeText(List<TextRun> runs, void Function(PixelBuffer? image) onDone);
}
