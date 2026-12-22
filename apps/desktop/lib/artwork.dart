import 'package:inkframe_templates/inkframe_templates.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:qr/qr.dart';

const templates = {
  0: '林间小屋',
  4: '像素猫咪',
  5: '草帽海报',
  6: '阅读小屋',
  7: '像素小岛',
  8: '月夜小魔女',
  9: '冬日水晶球'
};
const fits = ['保持比例 · 留白', '铺满画布 · 裁切', '拉伸填满'];
const algorithms = ['Floyd–Steinberg', 'Atkinson', 'Bayer 4×4', '无抖动'];

extension CanvasSize on DisplayProfile {
  Size get canvas => Size(width.toDouble(), height.toDouble());
}

final canvasCenter = DisplayProfile.c4.canvas.center(Offset.zero);
const fontNames = ['微软雅黑', '宋体', '黑体', 'Arial', '等宽'];
const fontFamilies = [
  'Microsoft YaHei',
  'SimSun',
  'SimHei',
  'Arial',
  'Consolas'
];

enum ElementKind { text, qr, rectangle, circle, frame }

class Lettering {
  ElementKind kind = ElementKind.text;
  int font = 0, alignment = 0;
  bool bold = true, visible = true, locked = false;
  bool get isText => kind == ElementKind.text;
  bool get isQr => kind == ElementKind.qr;
  bool get movable => visible && !locked;
  Size canvas = DisplayProfile.c4.canvas;
  double get shapeRatio => kind == ElementKind.frame
      ? canvas.aspectRatio
      : kind == ElementKind.circle
          ? 1
          : 4 / 3;
  String text;
  Offset center;
  double size;
  int color;
  Lettering(this.text,
      {Offset? center, this.size = 32, this.color = 0xffde3832})
      : center = center ?? canvasCenter;
  Lettering.fromJson(Map data)
      : text = data['text'],
        center = Offset(data['x'], data['y']),
        size = data['size'],
        color = data['color'] {
    kind = ElementKind.values.byName(data['kind'] ?? 'text');
    font = data['font'] ?? 0;
    alignment = data['align'] ?? 0;
    bold = data['bold'] ?? true;
    visible = data['visible'] ?? true;
    locked = data['locked'] ?? false;
  }
  Map<String, dynamic> toJson() => {
        'text': text,
        'kind': kind.name,
        'font': font,
        'align': alignment,
        'bold': bold,
        'visible': visible,
        'locked': locked,
        'x': center.dx,
        'y': center.dy,
        'size': size,
        'color': color
      };

  TextPainter layout() => TextPainter(
      text: TextSpan(
          text: text.isEmpty ? ' ' : text,
          style: TextStyle(
              fontSize: size,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: Color(color),
              fontFamily: fontFamilies[font],
              fontFamilyFallback: const ['PingFang SC', 'Segoe UI'])),
      textAlign: [TextAlign.left, TextAlign.center, TextAlign.right][alignment],
      textWidthBasis: TextWidthBasis.longestLine,
      textDirection: TextDirection.ltr)
    ..layout(maxWidth: math.max(1, canvas.width - 16));
  Rect bounds(Size extent) => Rect.fromCenter(
      center: center, width: extent.width, height: extent.height);
  Rect get rect {
    if (!isText) {
      if (isQr) {
        final side = (qr.moduleCount + 8) * qrScale.toDouble();
        return Offset((center.dx - side / 2).roundToDouble(),
                (center.dy - side / 2).roundToDouble()) &
            Size.square(side);
      }
      return bounds(Size(size * shapeRatio, size));
    }
    final p = layout();
    final r = bounds(p.size);
    p.dispose();
    return r;
  }

  void constrain() {
    final minimum = isQr ? (qr.moduleCount + 8).toDouble() : 8.0;
    final limit = isText
        ? canvas.height * .48
        : math.min(canvas.height - 4, (canvas.width - 4) / shapeRatio);
    if (minimum > limit) throw StateError('Element exceeds panel area');
    size = size.clamp(minimum, limit);
    var r = rect;
    while (r.height > canvas.height - 8 && size > 8) {
      size = math.max(8, size - 2);
      r = rect;
    }
    if (r.height > canvas.height || r.width > canvas.width)
      throw StateError("Layer does not fit");
    center = Offset(center.dx.clamp(r.width / 2, canvas.width - r.width / 2),
        center.dy.clamp(r.height / 2, canvas.height - r.height / 2));
  }

  QrImage? _matrix;
  String? _encoded;
  QrImage get qr {
    if (_encoded != text) {
      _matrix = QrImage(QrCode.fromData(
          data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
      _encoded = text;
    }
    return _matrix!;
  }

  int get qrScale => (size / (qr.moduleCount + 8))
      .floor()
      .clamp(1, canvas.shortestSide.toInt());
  bool contains(Offset point, double tolerance) {
    final r = rect;
    if (!r.inflate(tolerance).contains(point)) return false;
    return kind != ElementKind.frame ||
        !r.deflate(4 + tolerance).contains(point);
  }

  void draw(Canvas c) {
    if (!visible) return;
    if (isText) {
      final p = layout();
      p.paint(c, bounds(p.size).topLeft);
      p.dispose();
      return;
    }
    final r = rect;
    final paint = Paint()..color = Color(color);
    switch (kind) {
      case ElementKind.qr:
        final unit = qrScale.toDouble();
        paint
          ..isAntiAlias = false
          ..color = Colors.white;
        c.drawRect(r, paint);
        paint.color = Colors.black;
        for (int row = 0; row < qr.moduleCount; row++) {
          for (int col = 0; col < qr.moduleCount; col++) {
            if (qr.isDark(row, col))
              c.drawRect(
                  Rect.fromLTWH(r.left + (4 + col) * unit,
                      r.top + (4 + row) * unit, unit, unit),
                  paint);
          }
        }
      case ElementKind.frame:
        c.drawRect(
            r.deflate(2),
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4);
      case ElementKind.rectangle:
        c.drawRect(r, paint);
      case ElementKind.circle:
        c.drawOval(r, paint);
      case ElementKind.text:
        break;
    }
  }
}

class Artwork {
  bool flipX = false, flipY = false;
  double angle = 0;
  final calibration = <String, List<int>>{};
  List<int> get palette => calibration[profile.id] ?? profile.palette;
  String name = 'Forest cabin';
  final texts = <Lettering>[];
  double zoom = 1;
  Offset pan = Offset.zero;

  Size get canvas => profile.canvas;
  Offset get center => canvas.center(Offset.zero);
  void switchPanel(DisplayProfile next) {
    final old = canvas;
    final target = next.canvas;
    final sx = target.width / old.width, sy = target.height / old.height;
    final adjusted = <Lettering>[];
    for (final item in texts) {
      final copy = Lettering.fromJson(item.toJson())
        ..canvas = target
        ..center = Offset(item.center.dx / old.width * target.width,
            item.center.dy / old.height * target.height)
        ..size = item.size * math.min(sx, sy);
      copy.constrain();
      adjusted.add(copy);
    }
    texts
      ..clear()
      ..addAll(adjusted);
    profile = next;
    if (!next.colors.methods.contains(method))
      method = next.colors.methods.first;
    if (target != old) resetFrame(fit);
  }

  Size baseSize(Size image) {
    final oriented = rotation.isEven ? image : Size(image.height, image.width);
    if (fit == 2) return canvas;
    final radians = angle * math.pi / 180;
    final cos = math.cos(radians).abs(), sin = math.sin(radians).abs();
    if (fit == 1)
      return oriented *
          math.max((canvas.width * cos + canvas.height * sin) / oriented.width,
              (canvas.height * cos + canvas.width * sin) / oriented.height);
    final sx = canvas.width / (oriented.width * cos + oriented.height * sin),
        sy = canvas.height / (oriented.height * cos + oriented.width * sin);
    return oriented * (fit == 0 ? math.min(sx, sy) : math.max(sx, sy));
  }

  void move(Size image, Offset target) {
    final size = baseSize(image) * zoom;
    final radians = angle * math.pi / 180;
    final c = math.cos(radians).abs(), s = math.sin(radians).abs();
    // Clamp along the rotated image axes so the four canvas corners stay covered.
    if (fit == 1 && zoom >= 1) {
      final limitX = math.max(
          0.0, (size.width - canvas.width * c - canvas.height * s) / 2);
      final limitY = math.max(
          0.0, (size.height - canvas.height * c - canvas.width * s) / 2);
      final u = Offset(math.cos(radians) * (flipX ? -1 : 1),
          math.sin(radians) * (flipY ? -1 : 1));
      final v = Offset(-u.dy, u.dx);
      double projection(Offset axis, double max) =>
          (target.dx * axis.dx + target.dy * axis.dy).clamp(-max, max);
      pan = u * projection(u, limitX) + v * projection(v, limitY);
      return;
    }
    final x = (size.width * c + size.height * s - canvas.width).abs() / 2,
        y = (size.height * c + size.width * s - canvas.height).abs() / 2;
    pan = Offset(target.dx.clamp(-x, x), target.dy.clamp(-y, y));
  }

  void scaleAt(Size image, double factor, Offset cursor) {
    final old = zoom;
    zoom = factor.clamp(.25, 16.0);
    final anchor = cursor - center;
    move(image, anchor + (pan - anchor) * (zoom / old));
  }

  void resetFrame(int mode) {
    fit = mode;
    zoom = 1;
    pan = Offset.zero;
  }

  DisplayProfile profile = DisplayProfile.c4;
  Dither method = Dither.floyd;
  int rotation = 0, fit = 0;
  List<double> levels = [0, 0, 0];
  int? template = 0;
  Uint8List? bytes;

  Artwork();
  Artwork.fromJson(Map<String, dynamic> data, this.bytes) {
    name = data['name'];
    profile = DisplayProfile.resolve(data['profile_id'] ?? data['profile']);
    flipX = data['flipX'] ?? false;
    flipY = data['flipY'] ?? false;
    angle = (data['angle'] as num?)?.toDouble() ?? 0;
    for (final entry in (data['calibration'] as Map? ?? {}).entries) {
      final key = DisplayProfile.resolve(entry.key);
      final values = List<int>.from(entry.value);
      if (values.length == key.palette.length) calibration[key.id] = values;
    }
    zoom = (data['zoom'] as num?)?.toDouble() ?? 1;
    pan = Offset(data['dx'] ?? 0.0, data['dy'] ?? 0.0);
    for (final item in data['texts'] ?? []) {
      texts.add(Lettering.fromJson(item)..canvas = canvas);
    }
    final legacy = data['caption'] as String?;
    if (legacy != null && legacy.isNotEmpty && texts.isEmpty) {
      final layer = Lettering(legacy, size: 22);
      layer.center =
          const Offset(12, 256) + layer.rect.size.center(Offset.zero);
      layer.constrain();
      texts.add(layer);
    }
    template = data['template'];

    method = Dither.values.byName(data['method']);
    if (!profile.colors.methods.contains(method))
      method = profile.colors.methods.first;
    rotation = data['rotation'];
    fit = data['fit'];
    levels = List<double>.from(data['levels']);
  }
  Map<String, dynamic> toJson() => {
        'name': name,
        'flipX': flipX,
        'flipY': flipY,
        'angle': angle,
        'calibration': {
          for (final k in calibration.keys) k: List<int>.of(calibration[k]!)
        },
        'texts': texts
            .where((e) => e.text.trim().isNotEmpty)
            .map((e) => e.toJson())
            .toList(),
        'zoom': zoom,
        'dx': pan.dx,
        'dy': pan.dy,
        'template': template,
        'profile_id': profile.id,
        'profile': profile.colors.id.toLowerCase(),
        'method': method.name,
        'rotation': rotation,
        'fit': fit,
        'levels': List<double>.of(levels)
      };
}

void _text(
    Canvas c, String value, double x, double y, double size, Color color) {
  final p = TextPainter(
      text: TextSpan(
          text: value,
          style: TextStyle(
              color: color,
              fontSize: size,
              fontWeight: FontWeight.bold,
              fontFamily: 'Microsoft YaHei',
              fontFamilyFallback: const ['PingFang SC', 'Segoe UI'])),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…')
    ..layout(maxWidth: 390 - x);
  p.paint(c, Offset(x, y));
  p.dispose();
}

ui.Image templateImage(int id) {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  const ink = Color(0xff171717), red = Color(0xffde3832);
  void rect(double x, double y, double w, double h, int color) =>
      c.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = Color(color));
  c.drawColor(id < 0 ? Colors.white : const Color(0xfffaf4df), BlendMode.src);
  switch (id) {
    case 0:
      c.drawRect(
          const Rect.fromLTWH(0, 0, 400, 300),
          Paint()
            ..shader = ui.Gradient.linear(
                Offset.zero,
                const Offset(400, 300),
                const [Color(0xff1c395a), Color(0xff9ab6be), Color(0xffeacb8a)],
                const [0, .55, 1]));
      c.drawCircle(
          const Offset(320, 65), 31, Paint()..color = const Color(0xfff5cf46));
      for (int i = 0; i < 8; i++) {
        final x = i * 65.0;
        c.drawPath(
            Path()
              ..moveTo(x - 35, 255)
              ..lineTo(x + 20, 95 + i % 3 * 18.0)
              ..lineTo(x + 80, 255)
              ..close(),
            Paint()..color = Color(i.isOdd ? 0xff294b42 : 0xff193b38));
      }
      rect(0, 250, 400, 50, 0xfff2e7d1);
      rect(0, 275, 400, 25, 0xffc7443a);
      rect(120, 145, 120, 105, 0xffe9d8bc);
      rect(105, 108, 150, 55, 0xffb83d39);
      rect(135, 160, 90, 80, 0xfff7edda);
      rect(165, 190, 30, 60, 0xff202125);
      rect(139, 174, 19, 22, 0xffeabf47);
      rect(202, 174, 19, 22, 0xffeabf47);
    case 1:
      _text(c, '09:41', 30, 65, 80, ink);
      _text(c, 'MON · DEC 18', 38, 172, 22, ink);
    case 2:
      _text(c, 'MAKE IT', 20, 50, 64, ink);
      _text(c, 'HAPPEN.', 20, 125, 64, red);
    case 3:
      _text(c, 'SINGAPORE', 25, 26, 24, ink);
      _text(c, '29°', 25, 70, 95, ink);
      _text(c, 'SUNNY', 230, 133, 24, red);
  }
  final pic = recorder.endRecording();
  final result = pic.toImageSync(400, 300);
  pic.dispose();
  return result;
}

Future<ui.Image> decodeSource(Artwork art) async {
  if (illustrations.containsKey(art.template))
    return illustration(art.template!);
  if (art.template != null) return templateImage(art.template!);
  final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(art.bytes!),
      getTargetSize: (w, h) {
    final ratio = math.min(
        1.0, math.min(8192 / math.max(w, h), math.sqrt(24000000 / (w * h))));
    return ui.TargetImageSize(
        width: math.max(1, (w * ratio).round()),
        height: math.max(1, (h * ratio).round()));
  });
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

ui.Image compose(Artwork art, ui.Image image) {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)
    ..drawColor(Colors.white, BlendMode.src)
    ..save()
    ..translate(art.center.dx + art.pan.dx, art.center.dy + art.pan.dy)
    ..scale(art.flipX ? -1 : 1, art.flipY ? -1 : 1)
    ..rotate(art.rotation * math.pi / 2 + art.angle * math.pi / 180);
  final original = Size(image.width.toDouble(), image.height.toDouble());
  final size = art.baseSize(original) * art.zoom;
  c.drawImageRect(
      image,
      Offset.zero & original,
      Rect.fromCenter(
          center: Offset.zero,
          width: art.rotation.isEven ? size.width : size.height,
          height: art.rotation.isEven ? size.height : size.width),
      Paint()..filterQuality = FilterQuality.high);
  c.restore();
  for (final layer in art.texts) {
    layer.draw(c);
  }
  final pic = rec.endRecording();
  final result = pic.toImageSync(art.profile.width, art.profile.height);
  pic.dispose();
  return result;
}

typedef Request = (Uint8List, DisplayProfile, Dither, List<double>);
// Keep QR modules and their quiet zones binary even when contrast is reduced.
// Respect opaque elements painted above the code by checking the source pixels.
void preserveCodes(Artwork art, Uint8List source, Uint8List result) {
  for (final layer in art.texts.where((e) => e.visible && e.isQr)) {
    final region = layer.rect.intersect(Offset.zero & art.canvas);
    for (int y = region.top.toInt(); y < region.bottom; y++) {
      for (int x = region.left.toInt(); x < region.right; x++) {
        final i = 4 * (y * art.profile.width + x);
        final value = source[i];
        if ((value == 0 || value == 255) &&
            source[i + 1] == value &&
            source[i + 2] == value) {
          final color = art.profile.colors.ink(value == 0
              ? art.profile.colors.darkInk
              : art.profile.colors.lightInk);
          result[i] = color >> 16;
          result[i + 1] = color >> 8;
          result[i + 2] = color;
        }
      }
    }
  }
}

Uint8List processImage(Request r) => convertFrame(r.$1, r.$2, r.$3,
    brightness: r.$4[0], contrast: r.$4[1], saturation: r.$4[2]);

Future<ui.Image> toImage(Uint8List bytes, DisplayProfile profile) {
  final result = Completer<ui.Image>();
  ui.decodeImageFromPixels(bytes, profile.width, profile.height,
      ui.PixelFormat.rgba8888, result.complete);
  return result.future;
}
