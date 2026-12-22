import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'codec.dart';
import 'document.dart';
import 'text_spec.dart';
import 'vector.dart';

/// Native `.constable` project format: a zip containing `document.json`,
/// one PNG per non-empty cel and vector path JSON.
abstract final class ProjectFormat {
  static const extension = 'constable';
  static const version = 1;

  static Uint8List encode(Document doc) {
    final archive = Archive();
    final cels = <Map<String, Object?>>[];
    for (final e in doc.celEntries) {
      final parts = e.key.split(':');
      final cel = e.value;
      final entry = <String, Object?>{'layer': parts[0], 'frame': parts[1]};
      if (!cel.image.isEmpty) {
        final name = 'cels/${parts[0]}_${parts[1]}.png';
        final png = Codec.encode([cel.image.toBuffer()], 'png');
        archive.addFile(ArchiveFile(name, png.length, png));
        entry['image'] = name;
      }
      if (cel.paths.isNotEmpty) entry['paths'] = [for (final p in cel.paths) p.toJson()];
      if (cel.text != null) entry['text'] = cel.text!.toJson();
      if (entry.length > 2) cels.add(entry);
    }
    final json = {
      'format': 'constable',
      'version': version,
      'name': doc.name,
      'width': doc.width,
      'height': doc.height,
      'palette': doc.palette,
      'layers': [for (final l in doc.layers) l.toJson()],
      'frames': [for (final f in doc.frames) f.toJson()],
      'cels': cels,
      'activeLayer': doc.activeLayerIndex,
      'activeFrame': doc.activeFrameIndex,
      'primaryColor': doc.primaryColor,
      'secondaryColor': doc.secondaryColor,
      'settings': doc.settings,
    };
    final bytes = utf8.encode(const JsonEncoder.withIndent(' ').convert(json));
    archive.addFile(ArchiveFile('document.json', bytes.length, bytes));
    return ZipEncoder().encodeBytes(archive);
  }

  static Document decode(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docFile = archive.findFile('document.json');
    if (docFile == null) throw const FormatException('missing document.json');
    final j = jsonDecode(utf8.decode(docFile.content)) as Map<String, Object?>;
    if (j['format'] != 'constable') throw const FormatException('not a Constable project');
    final doc = Document(
      width: j['width'] as int,
      height: j['height'] as int,
      name: j['name'] as String? ?? 'Untitled',
      palette: (j['palette'] as List?)?.cast<int>(),
      addDefaultContent: false,
    );
    for (final l in (j['layers'] as List)) {
      doc.layers.add(Layer.fromJson((l as Map).cast()));
    }
    for (final f in (j['frames'] as List)) {
      doc.frames.add(Frame.fromJson((f as Map).cast()));
    }
    for (final c in (j['cels'] as List? ?? const [])) {
      final m = (c as Map).cast<String, Object?>();
      final cel = doc.cel(m['layer'] as String, m['frame'] as String);
      final imgName = m['image'] as String?;
      if (imgName != null) {
        final f = archive.findFile(imgName);
        final decoded = f == null ? null : Codec.decode(f.content, format: 'png');
        if (decoded != null) cel.image.writeBuffer(decoded.frames.first);
        cel.image.takeDirty();
      }
      for (final p in (m['paths'] as List? ?? const [])) {
        cel.paths.add(VectorPath.fromJson((p as Map).cast()));
      }
      if (m['text'] is Map) cel.text = TextSpec.fromJson((m['text'] as Map).cast());
      if (cel.paths.isNotEmpty) cel.markVectorsChanged();
    }
    doc.activeLayerIndex = (j['activeLayer'] as int? ?? 0).clamp(0, doc.layers.length - 1);
    doc.activeFrameIndex = (j['activeFrame'] as int? ?? 0).clamp(0, doc.frames.length - 1);
    doc.primaryColor = j['primaryColor'] as int? ?? doc.primaryColor;
    doc.secondaryColor = j['secondaryColor'] as int? ?? doc.secondaryColor;
    doc.settings.addAll((j['settings'] as Map?)?.cast<String, Object?>() ?? const {});
    doc.dirty = false;
    return doc;
  }
}
