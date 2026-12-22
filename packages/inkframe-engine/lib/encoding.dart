import 'dart:typed_data';

import 'package:display_profiles/display_profiles.dart';

/// Implement only after validating the panel's bit order, planes, row stride
/// and color codes. A palette offset is never a wire value.
abstract interface class FrameEncoder {
  String get format;
  int get version;
  Uint8List encode(DisplayProfile panel, Uint8List quantizedRgba);
}

final class EncoderRegistry {
  final Map<(String, int), FrameEncoder> _entries = {};
  EncoderRegistry(Iterable<FrameEncoder> entries) {
    for (final e in entries) {
      final key = (e.format, e.version);
      if (_entries.containsKey(key)) throw ArgumentError('Duplicate encoder');
      _entries[key] = e;
    }
  }
  Uint8List encode(DisplayProfile panel, Uint8List frame) {
    final spec = panel.encoding;
    if (!DisplayProfile.values.contains(panel) ||
        !panel.verified ||
        spec == null)
      throw StateError('Unverified panel');
    if (frame.length != panel.width * panel.height * 4)
      throw ArgumentError('Frame length mismatch');
    final encoder = _entries[(spec.format, spec.version)];
    if (encoder == null)
      throw UnsupportedError('No encoder for ${spec.format} v${spec.version}');
    return encoder.encode(panel, frame);
  }
}

/// JD79668 4-color MSB-first 2bpp encoder: Black=0, White=1, Yellow=2, Red=3.
/// Packs 4 pixels per byte, row-major left-to-right (400x300 -> 30,000 bytes).
Uint8List encodeJd79668Bwry(
  Uint8List rgba, {
  int width = 400,
  int height = 300,
}) {
  final pixelCount = width * height;
  if (rgba.length != pixelCount * 4) {
    throw ArgumentError(
      'Expected ${pixelCount * 4} RGBA bytes, got ${rgba.length}',
    );
  }
  if (width % 4 != 0) {
    throw ArgumentError('Width must be divisible by 4');
  }

  // Palette RGB values matching DisplayProfile.c4
  const paletteRgb = [
    (0x17, 0x17, 0x17), // 0: black
    (0xfa, 0xf7, 0xe8), // 1: white
    (0xf2, 0xc7, 0x2b), // 2: yellow
    (0xde, 0x38, 0x32), // 3: red
  ];

  int nearestCode(int r, int g, int b) {
    var best = 1;
    var bestDist = 0x7fffffff;
    for (var i = 0; i < 4; i++) {
      final (pr, pg, pb) = paletteRgb[i];
      final dr = r - pr;
      final dg = g - pg;
      final db = b - pb;
      final d = dr * dr + dg * dg + db * db;
      if (d == 0) return i;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  final out = Uint8List(pixelCount ~/ 4);
  for (var i = 0; i < out.length; i++) {
    final base = i * 16;
    final p0 = nearestCode(rgba[base], rgba[base + 1], rgba[base + 2]);
    final p1 = nearestCode(rgba[base + 4], rgba[base + 5], rgba[base + 6]);
    final p2 = nearestCode(rgba[base + 8], rgba[base + 9], rgba[base + 10]);
    final p3 = nearestCode(rgba[base + 12], rgba[base + 13], rgba[base + 14]);
    out[i] = (p0 << 6) | (p1 << 4) | (p2 << 2) | p3;
  }
  return out;
}

final class Jd79668BwryEncoder implements FrameEncoder {
  const Jd79668BwryEncoder();

  @override
  String get format => 'jd79668_bwry_msb';

  @override
  int get version => 1;

  @override
  Uint8List encode(DisplayProfile panel, Uint8List quantizedRgba) {
    return encodeJd79668Bwry(
      quantizedRgba,
      width: panel.width,
      height: panel.height,
    );
  }
}

/// GDEY042Z98 RAM order: 0x24 (zero = black), then 0x26 (one = red).
/// Each scan line starts at bit 7. Red pixels leave the black plane white.
Uint8List encodeSsd1683Bwr(
  Uint8List rgba, {
  int width = 400,
  int height = 300,
}) {
  if (width <= 0 ||
      height <= 0 ||
      width % 8 != 0 ||
      rgba.length != width * height * 4) {
    throw ArgumentError('Expected byte-aligned RGB pixels in RGBA order');
  }
  final plane = width * height ~/ 8;
  final out = Uint8List(plane * 2)..fillRange(0, plane, 255);
  final colors = DisplayProfile.c3.colors;
  final black = colors.ink('black') & 0xffffff;
  final red = colors.ink('red') & 0xffffff;
  final white = colors.ink('white') & 0xffffff;
  for (var i = 0; i < width * height; i++) {
    final offset = i * 4;
    final rgb =
        (rgba[offset] << 16) | (rgba[offset + 1] << 8) | rgba[offset + 2];
    final mask = 0x80 >> (i % 8);
    if (rgb == black || rgb == 0) {
      out[i ~/ 8] &= ~mask;
    } else if (rgb == red || rgb == 0xff0000) {
      out[plane + i ~/ 8] |= mask;
    } else if (rgb != white && rgb != 0xffffff) {
      throw ArgumentError('Quantize pixels to the C3 palette first');
    }
  }
  return out;
}

Uint8List encodePanelFrame(DisplayProfile panel, Uint8List rgba) {
  if (panel == DisplayProfile.c3)
    return encodeSsd1683Bwr(rgba, width: panel.width, height: panel.height);
  if (panel == DisplayProfile.c4)
    return encodeJd79668Bwry(rgba, width: panel.width, height: panel.height);
  throw UnsupportedError(panel.id);
}
