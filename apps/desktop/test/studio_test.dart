import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:inkframe_studio/artwork.dart';
import 'package:inkframe_studio/edits.dart';
import 'package:inkframe_studio/library.dart';
import 'package:inkframe_studio/main.dart';

void main() {
  testWidgets('closing during debounce writes the latest draft',
      (tester) async {
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp('studio-exit');
      try {
        final db = Library(temp);
        state.library = db;
        state.art.rotation = 2;
        state.render();
        expect(await state.requestExit(), ui.AppExitResponse.exit);
        expect((await db.load('draft')).rotation, 2);
      } finally {
        await temp.delete(recursive: true);
      }
    });
    await tester.pumpWidget(const SizedBox());
  });
  test('one drag is one undo and new edits discard redo without copying source',
      () {
    final source = Uint8List(20);
    final a = Artwork()..bytes = source;
    final edits = EditStack()..reset(a);
    for (int i = 1; i <= 100; i++) {
      a.pan = Offset(i.toDouble(), 0);
      edits.record(a, 'drag');
    }
    final before = edits.step(a, forward: false);
    expect(before.pan, Offset.zero);
    expect(before.bytes, same(source));
    expect(edits.changed, isFalse);
    expect(edits.canUndo, isFalse);
    expect(edits.step(before, forward: true).pan, const Offset(100, 0));
    final fresh = edits.step(a, forward: false)..rotation = 1;
    edits.record(fresh, null);
    expect(edits.canRedo, isFalse);
  });
  test(
      'overlapping draft saves restore latest snapshot and history caches only metadata',
      () async {
    final dir = await Directory.systemTemp.createTemp('inkframe-draft');
    addTearDown(() => dir.delete(recursive: true));
    final db = Library(dir);
    final a = Artwork()..bytes = Uint8List.fromList([23, 44]);
    final writes = <Future<void>>[];
    for (int i = 0; i < 5; i++) {
      a.levels[0] = i.toDouble();
      writes.add(db.save(a, 'draft', changed: i != 4, saved: i == 4));
    }
    a.levels[0] = 90;
    await Future.wait(writes);
    final (draft, changed, saved) = await db.loadDocument('draft');
    expect(draft.levels[0], 4);
    expect(changed, isFalse);
    expect(saved, isTrue);
    await db.save(a, '1.inkframe', preview: Uint8List.fromList([11]));
    final summary = db.summary('1.inkframe');
    expect(db.summary('1.inkframe'), same(summary));
    expect((await summary).containsKey('source'), isFalse);
    expect((await summary)['preview'], [11]);
  });
  testWidgets('undo, redo and cancel switching without losing edits',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1080);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    await tester.tap(find.text('旋转'));
    await tester.pump();
    expect(state.art.rotation, 1);
    await tester.tap(find.byTooltip('撤销'));
    await tester.pump();
    expect(state.art.rotation, 0);
    await tester.tap(find.byTooltip('重做'));
    await tester.pump();
    expect(state.art.rotation, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.pump();
    expect(state.art.rotation, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(state.art.rotation, 1);
    await tester.tap(find.text('新建画布'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('保留当前作品？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(state.art.rotation, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('wide PNG retains both edges through crop and PNG export',
      (tester) async {
    await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawColor(Colors.black, BlendMode.src);
      c.drawRect(
          const Rect.fromLTWH(0, 0, 1200, 1200), Paint()..color = Colors.white);
      c.drawRect(const Rect.fromLTWH(3600, 0, 1200, 1200),
          Paint()..color = Colors.red);
      final picture = rec.endRecording();
      final source = await picture.toImage(4800, 1200);
      final a = Artwork()
        ..template = null
        ..resetFrame(1)
        ..method = Dither.none
        ..bytes = (await source.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      source.dispose();
      picture.dispose();
      final full = await decodeSource(a);
      expect(full.width, 4800);
      const size = Size(4800, 1200);
      a.scaleAt(size, 2, canvasCenter);
      for (final side in [1, -1]) {
        a.move(size, Offset(side * 5000.0, 0));
        final input = compose(a, full);
        final pixels = (await input.toByteData())!.buffer.asUint8List();
        final result = await toImage(
            processImage((pixels, a.profile, a.method, a.levels)), a.profile);
        final png = await result.toByteData(format: ui.ImageByteFormat.png);
        final decoded = await decodeSource(Artwork()
          ..template = null
          ..bytes = png!.buffer.asUint8List());
        expect(decoded.width, 400);
        expect(decoded.height, 300);
        final rgba = (await decoded.toByteData())!;
        final expected = side == 1 ? 0xfaf7e8ff : 0xde3832ff;
        for (final x in [0, 200, 399]) {
          expect(rgba.getUint32((150 * 400 + x) * 4), expected);
        }
        decoded.dispose();
        result.dispose();
        input.dispose();
      }
      full.dispose();
    });
  });
  test('crop anchors the cursor and exposes the full wide image', () {
    final a = Artwork()..resetFrame(1);
    const image = Size(6000, 2000);
    expect(a.baseSize(image), const Size(900, 300));
    a.move(image, const Offset(450, 500));
    expect(a.pan, const Offset(250, 0));
    a.resetFrame(0);
    a.scaleAt(const Size(400, 300), 2, const Offset(250, 200));
    expect(a.pan, const Offset(-50, -50));
    a.resetFrame(0);
    expect(a.zoom, 1);
    expect(a.pan, Offset.zero);
  });
  testWidgets('type, move, resize and remove a text layer, then crop',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1450, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    final Artwork art = state.art;
    final board = find.byKey(const ValueKey('artboard'));
    await tester.tap(find.text('添加文字'));
    await tester.pump();
    await tester.enterText(find.byType(TextFormField), 'Hello');
    await tester.pump();
    await tester.tap(find.byTooltip('完成输入'));
    await tester.pump();
    final text = art.texts.single;
    expect(text.text, 'Hello');
    final before = text.center;
    await tester.dragFrom(
        tester.getTopLeft(board) + before * (tester.getSize(board).width / 400),
        const Offset(40, 28));
    await tester.pump();
    expect(text.center.dx, greaterThan(before.dx));
    await tester.drag(
        find.byKey(const ValueKey('text-resize')), const Offset(44, 24));
    await tester.pump();
    expect(text.size, greaterThan(32));
    await tester.tap(find.byTooltip('删除文字'));
    await tester.pump();
    expect(art.texts, isEmpty);
    await tester.tap(find.byTooltip('放大图片'));
    await tester.pump();
    expect(art.zoom, greaterThan(1));
    await tester.drag(board, const Offset(45, 10));
    await tester.pump();
    expect(art.pan.dx, greaterThan(0));
    await tester.tap(find.text('适配画布'));
    await tester.pump();
    expect(art.pan, Offset.zero);
    expect(art.zoom, 1);
    final origin = tester.getTopLeft(board);
    await tester.sendEventToBinding(PointerScrollEvent(
        position: tester.getCenter(board) + const Offset(48, 0),
        scrollDelta: const Offset(0, -120)));
    await tester.pump();
    expect(art.zoom, greaterThan(1));
    expect(art.pan.dx, lessThan(0));
    expect(tester.getTopLeft(board), origin);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 350));
  });
  test('every algorithm respects the selected palette', () {
    final pixels =
        Uint8List.fromList(List.generate(400 * 300 * 4, (i) => i % 256));
    for (final profile in DisplayProfile.values) {
      for (final method in Dither.values) {
        final result = convertFrame(pixels, profile, method);
        final colors = ByteData.sublistView(result);
        final used = <int>{
          for (int i = 0; i < result.length; i += 4) colors.getUint32(i)
        };
        expect(
            used.every((c) =>
                profile.palette.contains((c >> 8) | 0xff000000) &&
                c & 255 == 255),
            isTrue);
      }
    }
    expect(DisplayProfile.c4.nearestColor(0xfff2c72b), 0xfff2c72b);
    expect(DisplayProfile.c3.nearestColor(0xfff2c72b), isNot(0xfff2c72b));
    expect(() => convertFrame(Uint8List(1), DisplayProfile.c3, Dither.none),
        throwsArgumentError);
  });
  test('library restores original bytes and editing parameters', () async {
    final temp = await Directory.systemTemp.createTemp('studio-test');
    addTearDown(() => temp.delete(recursive: true));
    final db = Library(temp);
    final a = Artwork()
      ..bytes = Uint8List.fromList([1, 2, 3])
      ..template = null
      ..rotation = 1
      ..texts.add(Lettering('你好', center: const Offset(100, 75), size: 38))
      ..zoom = 2.5
      ..pan = const Offset(-20, 12)
      ..levels = [10, -20, 35];
    await db.save(a, '1.inkframe');
    final restored = await db.load((await db.list()).single);
    expect(restored.bytes, a.bytes);
    expect(restored.toJson(), a.toJson());
  });
  testWidgets('responsive editor and navigation', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [600, 900, 1024, 1200, 1440]) {
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpWidget(const InkFrameStudio(persistent: false));
      await tester.pump();
      expect(find.text('画布预览'), findsOneWidget);
    }
    await tester.tap(find.text('原图'));
    await tester.pump();
    expect(find.text('E-PAPER OUTPUT'), findsNothing);
    for (final title in ['模板中心', '作品历史', '设备连接', '固件 OTA', '设置', '图片创作']) {
      await tester.tap(find.text(title).first);
      await tester.pump();
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('new blank canvas is pure white and templates still load content',
      (tester) async {
    bool isAllPureWhite(Uint8List rgba) {
      for (var i = 0; i < rgba.length; i += 4) {
        if (rgba[i] != 255 ||
            rgba[i + 1] != 255 ||
            rgba[i + 2] != 255 ||
            rgba[i + 3] != 255) {
          return false;
        }
      }
      return true;
    }

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));

    await tester.runAsync(() async {
      expect(templates.keys, [0, 4, 5, 6, 7, 8, 9]);
      for (final i in [...templates.keys, 1, 2, 3]) {
        final tpl = await decodeSource(Artwork()..template = i);
        expect([tpl.width, tpl.height], [400, 300]);
        final bd = await tpl.toByteData(format: ui.ImageByteFormat.rawRgba);
        tpl.dispose();
        expect(isAllPureWhite(bd!.buffer.asUint8List()), isFalse,
            reason: 'template $i should render visible content');
      }

      await state.replace(Artwork()
        ..template = 0
        ..name = templates[0]!
        ..profile = state.art.profile);
      state.art.texts.add(Lettering('旧文字', center: const Offset(100, 75)));
      state.render();
      final beforeBd =
          await state.input!.toByteData(format: ui.ImageByteFormat.rawRgba);
      expect(isAllPureWhite(beforeBd!.buffer.asUint8List()), isFalse);
    });

    await tester.tap(find.text('新建画布'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('保留当前作品？'), findsOneWidget);
    await tester.tap(find.text('放弃修改'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(state.art.template, -1);
    expect(state.art.texts, isEmpty);

    await tester.runAsync(() async {
      final blankBd =
          await state.input!.toByteData(format: ui.ImageByteFormat.rawRgba);
      expect(isAllPureWhite(blankBd!.buffer.asUint8List()), isTrue);
    });
    await tester.pumpWidget(const SizedBox());
  });
}
