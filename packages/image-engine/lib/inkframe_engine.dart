import 'dart:typed_data';

enum Dither { floyd, atkinson, bayer, none }

/// ARGB preview values. Their order is independent of the panel encoding.
enum DisplayProfile {
  c3('Display C3', [0xff171717, 0xfffaf7e8, 0xffde3832]),
  c4('Display C4', [0xff171717, 0xfffaf7e8, 0xffde3832, 0xfff2c72b]);

  const DisplayProfile(this.label, this.palette);
  final String label;
  final List<int> palette;
  int get width => 400;
  int get height => 300;

  int nearestColor(int rgb) => _match((rgb >> 16 & 255).toDouble(),
      (rgb >> 8 & 255).toDouble(), (rgb & 255).toDouble());

  int _match(double r, double g, double b) {
    var best = palette.first;
    var distance = double.infinity;
    for (final color in palette) {
      final dr = r - (color >> 16 & 255);
      final dg = g - (color >> 8 & 255);
      final db = b - (color & 255);
      final d = .3 * dr * dr + .59 * dg * dg + .11 * db * db;
      if (d < distance) {
        best = color;
        distance = d;
      }
    }
    return best;
  }
}

const _floyd = [
  (1, 0, 7 / 16),
  (-1, 1, 3 / 16),
  (0, 1, 5 / 16),
  (1, 1, 1 / 16)
];
const _atkinson = [
  (1, 0, 1 / 8),
  (2, 0, 1 / 8),
  (-1, 1, 1 / 8),
  (0, 1, 1 / 8),
  (1, 1, 1 / 8),
  (0, 2, 1 / 8)
];
const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

/// Input must be composited onto an opaque background.
Uint8List convertFrame(Uint8List rgba, DisplayProfile profile, Dither method,
    {double brightness = 0, double contrast = 0, double saturation = 0}) {
  final w = profile.width, h = profile.height;
  if (rgba.length != w * h * 4) throw ArgumentError('Expected $w × $h RGBA');
  final work = Float32List(rgba.length);
  final output = Uint8List(rgba.length);
  final factor = 259 * (contrast + 255) / (255 * (259 - contrast));
  for (var i = 0; i < rgba.length; i += 4) {
    final gray = .299 * rgba[i] + .587 * rgba[i + 1] + .114 * rgba[i + 2];
    for (var j = 0; j < 3; j++) {
      final v = gray + (rgba[i + j] - gray) * (1 + saturation / 100);
      work[i + j] = (factor * (v - 128) + 128 + brightness).clamp(0.0, 255.0);
    }
  }
  final kernel = switch (method) {
    Dither.floyd => _floyd,
    Dither.atkinson => _atkinson,
    _ => const <(int, int, double)>[]
  };
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (w * y + x) * 4;
      final offset =
          method == Dither.bayer ? (_bayer[y % 4 * 4 + x % 4] - 7.5) * 5 : 0.0;
      final color = profile._match(
          work[i] + offset, work[i + 1] + offset, work[i + 2] + offset);
      output[i] = color >> 16;
      output[i + 1] = color >> 8;
      output[i + 2] = color;
      output[i + 3] = 255;
      for (final (dx, dy, weight) in kernel) {
        if (x + dx < 0 || x + dx >= w || y + dy >= h) continue;
        final dest = i + (dy * w + dx) * 4;
        for (var j = 0; j < 3; j++) {
          work[dest + j] =
              (work[dest + j] + (work[i + j] - output[i + j]) * weight)
                  .clamp(0.0, 255.0);
        }
      }
    }
  }
  return output;
}
