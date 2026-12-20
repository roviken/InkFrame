import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/artwork.dart';
import 'package:inkframe_studio/main.dart';

void main() {
  test('preview calibration leaves export intact', () {
    final source = Uint8List.fromList([23, 23, 23, 255]);
    expect(
        simulatePalette(source, [0xff171717], [0xff123456]), [18, 52, 86, 255]);
    expect(source, [23, 23, 23, 255]);
  });
  test('style and transforms round trip', () {
    final a = Artwork()
      ..flipX = true
      ..flipY = true
      ..angle = 35;
    a.calibration[a.profile.id] = [1, 2, 3, 4];
    a.texts.add(Lettering('A\nBC')
      ..bold = false
      ..alignment = 2
      ..font = 1
      ..locked = true);
    a.texts.add(Lettering('circle')
      ..kind = ElementKind.circle
      ..visible = false);
    expect(Artwork.fromJson(a.toJson(), null).toJson(), a.toJson());
  });
  testWidgets('check every QR module after extreme adjustments',
      (tester) async {
    await tester.runAsync(() async {
      final art = Artwork()..levels = [100, -100, 0];
      final code = Lettering('InkFrame-2026', size: 160)..kind = ElementKind.qr;
      art.texts.add(code);
      final photo = templateImage(0);
      final frame = compose(art, photo);
      final pixels = (await frame.toByteData())!.buffer.asUint8List();
      final result =
          processImage((pixels, art.profile, art.method, art.levels));
      preserveCodes(art, pixels, result);
      final region = code.rect;
      int errors = 0;
      for (int y = 0; y < region.height; y++)
        for (int x = 0; x < region.width; x++) {
          final row = y ~/ code.qrScale - 4, col = x ~/ code.qrScale - 4;
          final dark = row >= 0 &&
              col >= 0 &&
              row < code.qr.moduleCount &&
              col < code.qr.moduleCount &&
              code.qr.isDark(row, col);
          final i =
              ((region.top.toInt() + y) * 400 + region.left.toInt() + x) * 4;
          final rgb = (result[i] << 16) | (result[i + 1] << 8) | result[i + 2];
          if (rgb != (dark ? 0x171717 : 0xfaf7e8)) errors++;
        }
      expect(errors, 0);
      frame.dispose();
      photo.dispose();
    });
  });
  testWidgets('rotated cover keeps corners filled at extreme pan',
      (tester) async {
    await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawColor(const Color(0xff000000), BlendMode.src);
      final picture = rec.endRecording();
      final image = await picture.toImage(800, 300);
      for (final angle in [-132.0, 35.0, 90.0]) {
        final art = Artwork()
          ..fit = 1
          ..angle = angle
          ..flipX = true
          ..zoom = 1.5;
        art.move(const Size(800, 300), const Offset(500, -600));
        final output = compose(art, image);
        final bytes = (await output.toByteData())!;
        for (final x in [2, 397])
          for (final y in [2, 297]) {
            expect(bytes.getUint8((400 * y + x) * 4), 0);
          }
        output.dispose();
      }
      image.dispose();
      picture.dispose();
    });
  });
  testWidgets('insert shape, nudge, duplicate, hide and lock', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 1300);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    final Artwork art = state.art;
    Future<void> press(Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    await press(find.byTooltip('插入元素'));
    await press(find.text('圆形'));
    expect(art.texts.single.kind, ElementKind.circle);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(art.texts.single.center.dx, 201);
    await press(find.byTooltip('图层操作'));
    await press(find.text('复制'));
    expect(art.texts.length, 2);
    await press(find.byTooltip('隐藏').first);
    expect(art.texts.last.visible, false);
    await press(find.byTooltip('锁定').last);
    expect(art.texts.first.locked, true);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
