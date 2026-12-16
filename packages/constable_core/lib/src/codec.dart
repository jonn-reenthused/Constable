import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;

import 'pixel_buffer.dart';

class DecodedImage {
  final int width, height;
  final List<PixelBuffer> frames;
  final List<int> durations;
  DecodedImage(this.width, this.height, this.frames, this.durations);
}

/// Image and compression helpers backed by `package:image` / `package:archive`.
abstract final class Codec {
  static const decodableFormats = [
    'png', 'gif', 'bmp', 'jpg', 'jpeg', 'webp', 'tga', 'ico', 'cur', 'tif', 'tiff', 'psd', 'pnm',
  ];
  static const encodableFormats = ['png', 'gif', 'bmp', 'jpg', 'jpeg', 'tga', 'ico', 'cur', 'webp', 'tiff'];

  static PixelBuffer fromImage(img.Image image) {
    final rgba = image.convert(numChannels: 4, format: img.Format.uint8);
    final bytes = rgba.getBytes(order: img.ChannelOrder.rgba);
    return PixelBuffer.fromRgbaBytes(image.width, image.height, bytes);
  }

  static img.Image toImage(PixelBuffer buf) => img.Image.fromBytes(
        width: buf.width,
        height: buf.height,
        bytes: buf.toRgbaBytes().buffer,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );

  /// Decodes [bytes]. [format] is a file extension hint; when null the
  /// format is detected from the data.
  static DecodedImage? decode(Uint8List bytes, {String? format}) {
    final f = format?.toLowerCase();
    final image = switch (f) {
      'png' => img.decodePng(bytes),
      'gif' => img.decodeGif(bytes),
      'bmp' => img.decodeBmp(bytes),
      'jpg' || 'jpeg' => img.decodeJpg(bytes),
      'webp' => img.decodeWebP(bytes),
      'tga' => img.decodeTga(bytes),
      'ico' || 'cur' => img.decodeIco(bytes),
      'tif' || 'tiff' => img.decodeTiff(bytes),
      'psd' => img.decodePsd(bytes),
      'pnm' => img.decodePnm(bytes),
      _ => img.decodeImage(bytes),
    };
    if (image == null) return null;
    final frames = image.frames.isEmpty ? [image] : image.frames;
    return DecodedImage(
      image.width,
      image.height,
      [for (final fr in frames) fromImage(fr)],
      [for (final fr in frames) fr.frameDuration <= 0 ? 100 : fr.frameDuration],
    );
  }

  /// Encodes one or more frames. Multi-frame output is supported for gif,
  /// webp, tiff (and png as APNG).
  static Uint8List encode(List<PixelBuffer> frames, String format,
      {List<int>? durations, int quality = 90, int loop = 0}) {
    if (frames.isEmpty) throw ArgumentError('no frames to encode');
    final first = toImage(frames.first);
    if (frames.length > 1) {
      first.loopCount = loop;
      first.frameDuration = durations?.first ?? 100;
      for (var i = 1; i < frames.length; i++) {
        final fi = toImage(frames[i]);
        fi.frameDuration = durations != null && i < durations.length ? durations[i] : 100;
        first.addFrame(fi);
      }
    }
    final single = frames.length == 1;
    return switch (format.toLowerCase()) {
      'png' => img.encodePng(first, singleFrame: single),
      'gif' => encodeGif(frames, durations: durations, loop: loop),
      'bmp' => img.encodeBmp(first),
      'jpg' || 'jpeg' => img.encodeJpg(first, quality: quality),
      'tga' => img.encodeTga(first),
      'ico' => img.encodeIco(first, singleFrame: single),
      'cur' => img.encodeCur(first, singleFrame: single),
      'webp' => img.encodeWebP(first, singleFrame: single),
      'tif' || 'tiff' => img.encodeTiff(first, singleFrame: single),
      _ => throw ArgumentError('unsupported format "$format"'),
    };
  }

  /// GIF with an exact palette when the frames use at most 256 colours
  /// (alpha < 128 is treated as transparent), falling back to octree
  /// quantisation otherwise.
  static Uint8List encodeGif(List<PixelBuffer> frames, {List<int>? durations, int loop = 0}) {
    final colors = <int, int>{};
    var hasTransparent = false;
    for (final f in frames) {
      for (final c in f.data) {
        if ((c >>> 24) < 128) {
          hasTransparent = true;
        } else if (colors.length <= 256) {
          colors.putIfAbsent(c | 0xFF000000, () => colors.length);
        }
      }
    }
    final exact = colors.length + (hasTransparent ? 1 : 0) <= 256;
    final enc = img.GifEncoder(
        repeat: loop,
        dispose: 2,
        quantizerType: img.QuantizerType.octree,
        dither: img.DitherKernel.none);
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      final duration = ((durations != null && i < durations.length ? durations[i] : 100) / 10).round();
      if (!exact) {
        enc.addFrame(toImage(f), duration: duration);
        continue;
      }
      final n = colors.length + (hasTransparent ? 1 : 0);
      final palette = img.PaletteUint8(n < 2 ? 2 : n, 4);
      final offset = hasTransparent ? 1 : 0;
      if (hasTransparent) palette.setRgba(0, 0, 0, 0, 0);
      colors.forEach((c, idx) => palette.setRgba(idx + offset, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, 255));
      final image = img.Image(width: f.width, height: f.height, numChannels: 4, palette: palette);
      for (var y = 0; y < f.height; y++) {
        for (var x = 0; x < f.width; x++) {
          final c = f.data[y * f.width + x];
          image.setPixelIndex(x, y, (c >>> 24) < 128 ? 0 : colors[c | 0xFF000000]! + offset);
        }
      }
      enc.addFrame(image, duration: duration);
    }
    return enc.finish()!;
  }

  static Uint8List deflate(Uint8List data, {bool zlib = true}) =>
      zlib ? const ZLibEncoder().encodeBytes(data) : Deflate(data).getBytes();

  static Uint8List inflate(Uint8List data, {bool zlib = true}) => zlib
      ? Uint8List.fromList(const ZLibDecoder().decodeBytes(data))
      : Uint8List.fromList(Inflate(data).getBytes());

  static int crc32(Uint8List data) => getCrc32(data);
}
