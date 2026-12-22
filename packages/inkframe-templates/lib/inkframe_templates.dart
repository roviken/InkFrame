import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// IDs 1–3 are reserved for saved clock, quote and weather projects.
const illustrations = {
  4: 'cat',
  5: 'poster',
  6: 'room',
  7: 'island',
  8: 'witch',
  9: 'globe',
};

Future<ui.Image> illustration(int id) async {
  final bytes = await rootBundle.load(
    'packages/inkframe_templates/assets/${illustrations[id]!}.png',
  );
  final codec = await ui.instantiateImageCodec(
    bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    targetWidth: id == 5 ? 1000 : 800,
  );
  try {
    final source = (await codec.getNextFrame()).image;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(const Color(0xffffffff), BlendMode.src);
      void region(Rect src, Rect dest, {double gridX = 1, double gridY = 1}) {
        canvas.drawImageRect(
          source,
          Rect.fromLTRB(
            src.left * source.width / gridX,
            src.top * source.height / gridY,
            src.right * source.width / gridX,
            src.bottom * source.height / gridY,
          ),
          dest,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = (id == 5 && dest.left < 132 && dest.height > 5)
                ? const ColorFilter.matrix([
                    1.6,
                    0,
                    0,
                    0,
                    -50,
                    0,
                    1.6,
                    0,
                    0,
                    -50,
                    0,
                    0,
                    1.6,
                    0,
                    -50,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ])
                : null,
        );
      }

      if (id == 4) {
        // Preserve the square cells of the original 39 by 34 pixel grid.
        region(
          const Rect.fromLTWH(8, 6, 21, 19),
          const Rect.fromLTWH(53, 17, 294, 266),
          gridX: 39,
          gridY: 34,
        );
      } else if (id == 5) {
        // Reflow the portrait print into a landscape title strip and portrait.
        void poster(Rect src, Rect dest) =>
            region(src, dest, gridX: 2000, gridY: 2000);
        poster(
          const Rect.fromLTRB(573, 580, 1457, 1568),
          const Rect.fromLTWH(132, 0, 268, 300),
        );
        poster(
          const Rect.fromLTRB(557, 468, 742, 542),
          const Rect.fromLTWH(13, 104, 99, 40),
        );
        poster(
          const Rect.fromLTRB(754, 468, 1001, 542),
          const Rect.fromLTWH(16, 146, 100, 30),
        );
        poster(
          const Rect.fromLTRB(569, 322, 828, 333),
          const Rect.fromLTWH(16, 20, 100, 5),
        );
        poster(
          const Rect.fromLTRB(1325, 1590, 1466, 1660),
          const Rect.fromLTWH(16, 247, 70, 35),
        );
      } else if (id == 8) {
        canvas.drawColor(const Color(0xff1c1534), BlendMode.src);
        region(
          const Rect.fromLTWH(0, 0, 1, 1),
          const Rect.fromLTWH(50, 0, 300, 300),
        );
      } else if (id == 9) {
        region(
          const Rect.fromLTWH(0, 0.125, 1, 0.75),
          const Rect.fromLTWH(0, 0, 400, 300),
        );
      } else if (id == 7) {
        // Trim only the white top and bottom margins of the square artwork.
        region(
          const Rect.fromLTWH(0, 224, 2048, 1664),
          const Rect.fromLTWH(15.384615, 0, 369.23077, 300),
          gridX: 2048,
          gridY: 2048,
        );
      } else {
        region(
          const Rect.fromLTWH(0, 0, 1, 1),
          const Rect.fromLTWH(0, 0, 400, 300),
        );
      }
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(400, 300);
      } finally {
        picture.dispose();
      }
    } finally {
      source.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class TemplateThumb extends StatefulWidget {
  final int id;
  final ui.Image Function(int) renderLegacy;
  TemplateThumb(this.id, this.renderLegacy) : super(key: ValueKey(id));
  @override
  State<TemplateThumb> createState() => _ThumbState();
}

class _ThumbState extends State<TemplateThumb> {
  ui.Image? image;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    if (illustrations.containsKey(widget.id)) {
      load();
    } else {
      image = widget.renderLegacy(widget.id);
    }
  }

  Future<void> load() async {
    try {
      final result = await illustration(widget.id);
      if (!mounted) {
        result.dispose();
        return;
      }
      setState(() => image = result);
    } catch (e) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 4 / 3,
    child: failed
        ? const Center(child: Text('!'))
        : RawImage(image: image, fit: BoxFit.contain),
  );
  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }
}
