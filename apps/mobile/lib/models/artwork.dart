import 'package:inkframe_templates/inkframe_templates.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

enum MobileFitMode {
  contain('保持比例'),
  cover('铺满裁切'),
  stretch('拉伸填满');

  final String label;
  const MobileFitMode(this.label);
}

class MobileTemplateSpec {
  final int id;
  final String title;
  final String subtitle;
  const MobileTemplateSpec(this.id, this.title, this.subtitle);
}

const mobileTemplates = [
  MobileTemplateSpec(0, '林间小屋', '风景插画 · 四色氛围'),
  MobileTemplateSpec(4, '像素猫咪', '像素画 · 笑脸猫'),
  MobileTemplateSpec(5, '草帽海报', 'ONE PIECE · 1999'),
  MobileTemplateSpec(6, '阅读小屋', '夜读与猫咪'),
  MobileTemplateSpec(7, '像素小岛', '海岛与树下小屋'),
  MobileTemplateSpec(8, '月夜小魔女', '满月与飞天扫帚'),
  MobileTemplateSpec(9, '冬日水晶球', '雪中的暖灯小屋'),
];

String ditherDisplayName(Dither d) => switch (d) {
      Dither.floyd => 'Floyd–Steinberg',
      Dither.atkinson => 'Atkinson',
      Dither.bayer => 'Bayer 4×4',
      Dither.none => '无抖动',
    };

class MobileTextLayer {
  final String id;
  String text;
  double x;
  double y;
  double fontSize;
  int color;
  bool bold;
  int align; // 0: left, 1: center, 2: right
  bool visible;

  MobileTextLayer({
    required this.id,
    required this.text,
    this.x = 200,
    this.y = 150,
    this.fontSize = 28,
    this.color = 0xFF171717,
    this.bold = true,
    this.align = 1,
    this.visible = true,
  });

  MobileTextLayer copy() => MobileTextLayer(
        id: id,
        text: text,
        x: x,
        y: y,
        fontSize: fontSize,
        color: color,
        bold: bold,
        align: align,
        visible: visible,
      );

  factory MobileTextLayer.fromJson(Map<String, dynamic> json) =>
      MobileTextLayer(
        id: json['id'] as String? ??
            'layer_${DateTime.now().microsecondsSinceEpoch}',
        text: json['text'] as String? ?? '',
        x: (json['x'] as num?)?.toDouble() ?? 200,
        y: (json['y'] as num?)?.toDouble() ?? 150,
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 28,
        color: (json['color'] as num?)?.toInt() ?? 0xFF171717,
        bold: json['bold'] as bool? ?? true,
        align: (json['align'] as num?)?.toInt() ?? 1,
        visible: json['visible'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'x': x,
        'y': y,
        'fontSize': fontSize,
        'color': color,
        'bold': bold,
        'align': align,
        'visible': visible,
      };

  TextPainter layoutPainter(Size canvasSize) {
    final textAlign = switch (align) {
      0 => TextAlign.left,
      2 => TextAlign.right,
      _ => TextAlign.center,
    };
    return TextPainter(
      text: TextSpan(
        text: text.isEmpty ? ' ' : text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          color: Color(color),
          height: 1.2,
          fontFamilyFallback: const [
            'PingFang SC',
            'Microsoft YaHei',
            'sans-serif'
          ],
        ),
      ),
      textAlign: textAlign,
      textWidthBasis: TextWidthBasis.longestLine,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(16, canvasSize.width - 16));
  }

  Rect bounds(Size canvasSize) {
    final painter = layoutPainter(canvasSize);
    final r = Rect.fromCenter(
      center: Offset(x, y),
      width: math.max(24, painter.width + 8),
      height: math.max(20, painter.height + 4),
    );
    painter.dispose();
    return r;
  }

  bool contains(Offset point, Size canvasSize, {double tolerance = 14}) {
    if (!visible) return false;
    return bounds(canvasSize).inflate(tolerance).contains(point);
  }

  void constrain(Size canvasSize) {
    fontSize = fontSize.clamp(12.0, canvasSize.height * 0.45);
    final r = bounds(canvasSize);
    final halfW = math.min(r.width / 2, canvasSize.width / 2);
    final halfH = math.min(r.height / 2, canvasSize.height / 2);
    x = x.clamp(halfW, canvasSize.width - halfW);
    y = y.clamp(halfH, canvasSize.height - halfH);
  }

  void draw(Canvas canvas, Size canvasSize) {
    if (!visible || text.trim().isEmpty) return;
    final painter = layoutPainter(canvasSize);
    final topLeft = Offset(x - painter.width / 2, y - painter.height / 2);
    painter.paint(canvas, topLeft);
    painter.dispose();
  }
}

class MobileArtwork {
  String id;
  String name;
  DisplayProfile profile;
  Dither dither;
  bool ditherEnabled;
  MobileFitMode fitMode;
  int rotationTurns; // 0..3 quarter turns
  double angle; // fine rotation -45..45 degrees
  bool flipX;
  bool flipY;
  double zoom;
  Offset pan;
  double brightness; // -80..80
  double contrast; // -80..80
  double saturation; // -80..80
  bool detailBoost;
  int? templateId;
  Uint8List? sourceBytes;
  List<MobileTextLayer> layers;
  bool starred;
  DateTime updatedAt;

  MobileArtwork({
    String? id,
    this.name = '未命名作品',
    DisplayProfile? profile,
    this.dither = Dither.floyd,
    this.ditherEnabled = true,
    this.fitMode = MobileFitMode.cover,
    this.rotationTurns = 0,
    this.angle = 0,
    this.flipX = false,
    this.flipY = false,
    this.zoom = 1.0,
    this.pan = Offset.zero,
    this.brightness = 0,
    this.contrast = 18,
    this.saturation = 8,
    this.detailBoost = true,
    this.templateId = 0,
    this.sourceBytes,
    List<MobileTextLayer>? layers,
    this.starred = false,
    DateTime? updatedAt,
  })  : id = id ?? 'work_${DateTime.now().microsecondsSinceEpoch}',
        profile = profile ?? DisplayProfile.c4,
        layers = layers ?? [],
        updatedAt = updatedAt ?? DateTime.now();

  Size get canvasSize =>
      Size(profile.width.toDouble(), profile.height.toDouble());

  Offset get canvasCenter => canvasSize.center(Offset.zero);

  Dither get effectiveDither =>
      ditherEnabled && profile.colors.methods.contains(dither)
          ? dither
          : Dither.none;

  MobileArtwork copy() => MobileArtwork(
        id: id,
        name: name,
        profile: profile,
        dither: dither,
        ditherEnabled: ditherEnabled,
        fitMode: fitMode,
        rotationTurns: rotationTurns,
        angle: angle,
        flipX: flipX,
        flipY: flipY,
        zoom: zoom,
        pan: pan,
        brightness: brightness,
        contrast: contrast,
        saturation: saturation,
        detailBoost: detailBoost,
        templateId: templateId,
        sourceBytes: sourceBytes,
        layers: layers.map((e) => e.copy()).toList(),
        starred: starred,
        updatedAt: updatedAt,
      );

  void switchProfile(DisplayProfile next) {
    final oldSize = canvasSize;
    final nextSize = Size(next.width.toDouble(), next.height.toDouble());
    final sx = nextSize.width / oldSize.width;
    final sy = nextSize.height / oldSize.height;
    final scale = math.min(sx, sy);
    for (final layer in layers) {
      layer.x = layer.x * sx;
      layer.y = layer.y * sy;
      layer.fontSize = layer.fontSize * scale;
      layer.constrain(nextSize);
    }
    profile = next;
    if (!next.colors.methods.contains(dither)) {
      dither = next.colors.methods.first;
    }
    if (nextSize != oldSize) {
      zoom = 1.0;
      pan = Offset.zero;
    }
  }

  Size baseSize(Size imageSize) {
    final oriented = rotationTurns.isEven
        ? imageSize
        : Size(imageSize.height, imageSize.width);
    if (fitMode == MobileFitMode.stretch) return canvasSize;
    final radians = angle * math.pi / 180;
    final cos = math.cos(radians).abs();
    final sin = math.sin(radians).abs();
    if (fitMode == MobileFitMode.cover) {
      return oriented *
          math.max(
            (canvasSize.width * cos + canvasSize.height * sin) / oriented.width,
            (canvasSize.height * cos + canvasSize.width * sin) /
                oriented.height,
          );
    }
    final sx =
        canvasSize.width / (oriented.width * cos + oriented.height * sin);
    final sy =
        canvasSize.height / (oriented.height * cos + oriented.width * sin);
    return oriented * math.min(sx, sy);
  }

  void movePan(Size imageSize, Offset target) {
    final size = baseSize(imageSize) * zoom;
    final radians = angle * math.pi / 180;
    final c = math.cos(radians).abs();
    final s = math.sin(radians).abs();
    final maxX = math.max(
        40.0, (size.width * c + size.height * s - canvasSize.width).abs() / 2);
    final maxY = math.max(
        40.0, (size.height * c + size.width * s - canvasSize.height).abs() / 2);
    pan = Offset(target.dx.clamp(-maxX, maxX), target.dy.clamp(-maxY, maxY));
  }

  void resetTransform() {
    rotationTurns = 0;
    angle = 0;
    flipX = false;
    flipY = false;
    zoom = 1.0;
    pan = Offset.zero;
  }

  void resetColorAdjustments() {
    brightness = 0;
    contrast = 0;
    saturation = 0;
    detailBoost = false;
  }

  Map<String, dynamic> toJson({bool includeSource = true}) => {
        'id': id,
        'name': name,
        'profile_id': profile.id,
        'dither': dither.name,
        'ditherEnabled': ditherEnabled,
        'fitMode': fitMode.name,
        'rotationTurns': rotationTurns,
        'angle': angle,
        'flipX': flipX,
        'flipY': flipY,
        'zoom': zoom,
        'panX': pan.dx,
        'panY': pan.dy,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'detailBoost': detailBoost,
        'templateId': templateId,
        if (includeSource && sourceBytes != null)
          'sourceBase64': base64Encode(sourceBytes!),
        'layers': layers.map((e) => e.toJson()).toList(),
        'starred': starred,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory MobileArtwork.fromJson(Map<String, dynamic> json) {
    final profile = DisplayProfile.resolve(json['profile_id'] ?? 'c4');
    final ditherName = json['dither'] as String? ?? 'floyd';
    var dither = Dither.values.firstWhere(
      (d) => d.name == ditherName,
      orElse: () => profile.colors.methods.first,
    );
    if (!profile.colors.methods.contains(dither)) {
      dither = profile.colors.methods.first;
    }
    final fitName = json['fitMode'] as String? ?? 'cover';
    final fitMode = MobileFitMode.values.firstWhere(
      (f) => f.name == fitName,
      orElse: () => MobileFitMode.cover,
    );
    final sourceStr = json['sourceBase64'] as String?;
    return MobileArtwork(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '未命名作品',
      profile: profile,
      dither: dither,
      ditherEnabled: json['ditherEnabled'] as bool? ?? true,
      fitMode: fitMode,
      rotationTurns: (json['rotationTurns'] as num?)?.toInt() ?? 0,
      angle: (json['angle'] as num?)?.toDouble() ?? 0,
      flipX: json['flipX'] as bool? ?? false,
      flipY: json['flipY'] as bool? ?? false,
      zoom: (json['zoom'] as num?)?.toDouble() ?? 1.0,
      pan: Offset(
        (json['panX'] as num?)?.toDouble() ?? 0,
        (json['panY'] as num?)?.toDouble() ?? 0,
      ),
      brightness: (json['brightness'] as num?)?.toDouble() ?? 0,
      contrast: (json['contrast'] as num?)?.toDouble() ?? 18,
      saturation: (json['saturation'] as num?)?.toDouble() ?? 8,
      detailBoost: json['detailBoost'] as bool? ?? true,
      templateId: (json['templateId'] as num?)?.toInt(),
      sourceBytes: sourceStr != null ? base64Decode(sourceStr) : null,
      layers: (json['layers'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MobileTextLayer.fromJson)
          .toList(),
      starred: json['starred'] as bool? ?? false,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

void _drawTemplateText(
    Canvas c, String value, double x, double y, double size, Color color) {
  final p = TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: FontWeight.bold,
        fontFamilyFallback: const [
          'PingFang SC',
          'Microsoft YaHei',
          'sans-serif'
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 390 - x);
  p.paint(c, Offset(x, y));
  p.dispose();
}

ui.Image renderMobileTemplateImage(int id) {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  const ink = Color(0xFF171717);
  const red = Color(0xFFDE3832);
  void rect(double x, double y, double w, double h, int color) =>
      c.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = Color(color));
  c.drawColor(id < 0 ? Colors.white : const Color(0xFFFAF4DF), BlendMode.src);
  switch (id) {
    case 0:
      c.drawRect(
        const Rect.fromLTWH(0, 0, 400, 300),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(400, 300),
            const [Color(0xFF1C395A), Color(0xFF9AB6BE), Color(0xFFEACB8A)],
            const [0, 0.55, 1],
          ),
      );
      c.drawCircle(
        const Offset(320, 65),
        31,
        Paint()..color = const Color(0xFFF5CF46),
      );
      for (var i = 0; i < 8; i++) {
        final x = i * 65.0;
        c.drawPath(
          Path()
            ..moveTo(x - 35, 255)
            ..lineTo(x + 20, 95 + i % 3 * 18.0)
            ..lineTo(x + 80, 255)
            ..close(),
          Paint()..color = Color(i.isOdd ? 0xFF294B42 : 0xFF193B38),
        );
      }
      rect(0, 250, 400, 50, 0xFFF2E7D1);
      rect(0, 275, 400, 25, 0xFFC7443A);
      rect(120, 145, 120, 105, 0xFFE9D8BC);
      rect(105, 108, 150, 55, 0xFFB83D39);
      rect(135, 160, 90, 80, 0xFFF7EDDA);
      rect(165, 190, 30, 60, 0xFF202125);
      rect(139, 174, 19, 22, 0xFFEABF47);
      rect(202, 174, 19, 22, 0xFFEABF47);
    case 1:
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      const months = [
        'JAN',
        'FEB',
        'MAR',
        'APR',
        'MAY',
        'JUN',
        'JUL',
        'AUG',
        'SEP',
        'OCT',
        'NOV',
        'DEC',
      ];
      const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      final label =
          '${days[now.weekday - 1]} · ${months[now.month - 1]} ${now.day}';
      _drawTemplateText(c, '$hh:$mm', 30, 65, 80, ink);
      _drawTemplateText(c, label, 38, 172, 22, red);
    case 2:
      _drawTemplateText(c, 'MAKE IT', 20, 50, 64, ink);
      _drawTemplateText(c, 'HAPPEN.', 20, 125, 64, red);
      _drawTemplateText(c, '让灵感，停留在纸上。', 24, 220, 20, ink);
    case 3:
      _drawTemplateText(c, 'INKFRAME', 25, 26, 24, ink);
      _drawTemplateText(c, '26°', 25, 70, 95, ink);
      _drawTemplateText(c, 'SUNNY', 225, 133, 24, red);
      rect(25, 215, 350, 3, 0xFF171717);
      _drawTemplateText(c, 'AQI 28 · 适宜外出创作', 25, 232, 18, ink);
  }
  final pic = recorder.endRecording();
  final result = pic.toImageSync(400, 300);
  pic.dispose();
  return result;
}

Future<ui.Image> decodeMobileSourceImage(MobileArtwork art) async {
  if (art.sourceBytes == null) {
    if (illustrations.containsKey(art.templateId))
      return illustration(art.templateId!);
    return renderMobileTemplateImage(art.templateId ?? 0);
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(art.sourceBytes!);
  try {
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final ratio = math.min(
          1.0,
          math.min(8192 / math.max(w, h), math.sqrt(24000000 / (w * h))),
        );
        return ui.TargetImageSize(
          width: math.max(1, (w * ratio).round()),
          height: math.max(1, (h * ratio).round()),
        );
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

ui.Image composeMobileArtwork(MobileArtwork art, ui.Image image) {
  final size = art.canvasSize;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)
    ..drawColor(Colors.white, BlendMode.src)
    ..save()
    ..translate(
        art.canvasCenter.dx + art.pan.dx, art.canvasCenter.dy + art.pan.dy)
    ..scale(art.flipX ? -1 : 1, art.flipY ? -1 : 1)
    ..rotate(art.rotationTurns * math.pi / 2 + art.angle * math.pi / 180);

  final original = Size(image.width.toDouble(), image.height.toDouble());
  final target = art.baseSize(original) * art.zoom;
  c.drawImageRect(
    image,
    Offset.zero & original,
    Rect.fromCenter(
      center: Offset.zero,
      width: art.rotationTurns.isEven ? target.width : target.height,
      height: art.rotationTurns.isEven ? target.height : target.width,
    ),
    Paint()..filterQuality = FilterQuality.high,
  );
  c.restore();

  for (final layer in art.layers) {
    layer.draw(c, size);
  }

  final pic = rec.endRecording();
  final result = pic.toImageSync(art.profile.width, art.profile.height);
  pic.dispose();
  return result;
}

/// Applies a crisp 3x3 unsharp-mask pass in RGBA space to boost fine edges
/// before multi-color e-paper quantization.
Uint8List applyMobileDetailBoost(Uint8List rgba, int width, int height) {
  final out = Uint8List.fromList(rgba);
  const strength = 0.55;
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      final idx = (y * width + x) * 4;
      for (var ch = 0; ch < 3; ch++) {
        final c = rgba[idx + ch];
        final neighbors = (rgba[((y - 1) * width + x) * 4 + ch] +
                rgba[((y + 1) * width + x) * 4 + ch] +
                rgba[(y * width + x - 1) * 4 + ch] +
                rgba[(y * width + x + 1) * 4 + ch]) >>
            2;
        final boosted = c + ((c - neighbors) * strength).round();
        out[idx + ch] = boosted.clamp(0, 255);
      }
      out[idx + 3] = 255;
    }
  }
  return out;
}

Future<ui.Image> rgbaToUiImage(Uint8List rgba, int width, int height) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}
