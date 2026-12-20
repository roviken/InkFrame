import 'dart:io';
import 'dart:typed_data';

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/main.dart';
import 'package:inkframe_mobile/models/artwork.dart';
import 'package:inkframe_mobile/storage/works_store.dart';

void _pinZh(WidgetTester tester) {
  tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
  tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
}

void main() {
  testWidgets('navigates Home, Works, Device, Mine, Editor and OTA screens',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    _pinZh(tester);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.pumpAndSettle();
    expect(find.text('InkFrame'), findsOneWidget);
    expect(find.text('让灵感，停留在纸上。'), findsOneWidget);
    expect(find.text('选择图片'), findsOneWidget);

    await tester.tap(find.text('作品').last);
    await tester.pumpAndSettle();
    expect(find.text('我的作品'), findsOneWidget);

    await tester.tap(find.text('设备').last);
    await tester.pumpAndSettle();
    expect(find.text('管理你的墨水屏设备'), findsOneWidget);

    await tester.tap(find.text('检查并升级'));
    await tester.pumpAndSettle();
    expect(find.text('OTA 升级'), findsOneWidget);
    expect(find.text('开始 OTA 升级'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.text('InkFrame 用户'), findsOneWidget);

    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('四色预览'));
    await tester.pumpAndSettle();
    expect(find.text('图片编辑'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('黑色'), 120);
    expect(find.text('黑色'), findsOneWidget);
    expect(find.text('黄色'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('发送到 InkFrame →'), 120);
    expect(find.text('发送到 InkFrame →'), findsOneWidget);
  });

  testWidgets('switches editor panels and adds text layer', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    _pinZh(tester);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('四色预览'));
    await tester.pumpAndSettle();

    expect(find.text('亮度'), findsOneWidget);
    expect(find.text('细节增强'), findsOneWidget);

    await tester.tap(find.text('构图'));
    await tester.pumpAndSettle();
    expect(find.text('适配方式'), findsOneWidget);
    expect(find.text('左转90°'), findsOneWidget);

    await tester.tap(find.text('抖动'));
    await tester.pumpAndSettle();
    expect(find.text('四色抖动'), findsOneWidget);
    expect(find.text('Floyd–Steinberg'), findsOneWidget);

    await tester.tap(find.text('文字'));
    await tester.pumpAndSettle();
    expect(find.text('添加文字'), findsOneWidget);
  });

  test('MobileArtwork json roundtrip, detail boost and profile switch', () {
    final art = MobileArtwork(
      id: 'w_1',
      name: '测试海报',
      dither: Dither.atkinson,
      fitMode: MobileFitMode.contain,
      rotationTurns: 1,
      angle: 12.5,
      flipX: true,
      brightness: 10,
      contrast: 24,
      saturation: -12,
      detailBoost: true,
      layers: [
        MobileTextLayer(id: 't1', text: 'Hello', x: 200, y: 150, fontSize: 30),
      ],
    );

    final restored = MobileArtwork.fromJson(art.toJson());
    expect(restored.id, 'w_1');
    expect(restored.name, '测试海报');
    expect(restored.dither, Dither.atkinson);
    expect(restored.fitMode, MobileFitMode.contain);
    expect(restored.rotationTurns, 1);
    expect(restored.angle, 12.5);
    expect(restored.flipX, isTrue);
    expect(restored.brightness, 10);
    expect(restored.contrast, 24);
    expect(restored.saturation, -12);
    expect(restored.layers.length, 1);
    expect(restored.layers.first.text, 'Hello');

    restored.switchProfile(DisplayProfile.c3);
    expect(restored.profile, DisplayProfile.c3);

    final rgba = Uint8List.fromList(List.filled(4 * 4 * 4, 128));
    rgba[20] = 250;
    final boosted = applyMobileDetailBoost(rgba, 4, 4);
    expect(boosted.length, rgba.length);
    expect(boosted[20], greaterThanOrEqualTo(250));
  });

  test('WorksStore saves, lists, renames, stars and deletes works on disk',
      () async {
    final tmp = await Directory.systemTemp.createTemp('inkframe_mobile_test_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final store = WorksStore(rootDir: tmp);
    final art = MobileArtwork(id: 'work_a', name: '初始作品', templateId: 1);
    final fakePng = Uint8List.fromList([137, 80, 78, 71]);

    await store.saveWork(art, fakePng);
    var works = await store.listWorks();
    expect(works.length, 1);
    expect(works.first.name, '初始作品');

    await store.updateWorkMetadata('work_a', name: '新名称', starred: true);
    works = await store.listWorks();
    expect(works.first.name, '新名称');
    expect(works.first.starred, isTrue);

    final loaded = await store.loadWork('work_a');
    expect(loaded, isNotNull);
    expect(loaded!.name, '新名称');

    await store.deleteWork('work_a');
    works = await store.listWorks();
    expect(works, isEmpty);
  });

  testWidgets('MobileStudioController updates layers, transforms and undo/redo',
      (tester) async {
    final ctrl = MobileStudioController(persistent: false);
    ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
    addTearDown(ctrl.dispose);

    await tester.runAsync(() async {
      await ctrl.setContrast(35);
      expect(ctrl.contrast, 35);
      expect(ctrl.canUndo, isTrue);

      await ctrl.rotateQuarterTurns(1);
      expect(ctrl.artwork.rotationTurns, 1);

      await ctrl.undo();
      expect(ctrl.artwork.rotationTurns, 0);
      expect(ctrl.canRedo, isTrue);

      await ctrl.redo();
      expect(ctrl.artwork.rotationTurns, 1);

      final layer = await ctrl.addTextLayer(text: 'InkFrame');
      expect(ctrl.artwork.layers.length, 1);
      expect(ctrl.selectedLayerId, layer.id);

      await ctrl.saveCurrentWork(name: '测试保存');
      expect(ctrl.savedWorks.length, 1);
      expect(ctrl.savedWorks.first.name, '测试保存');

      await ctrl.deleteTextLayer(layer.id);
      expect(ctrl.artwork.layers, isEmpty);
      expect(ctrl.selectedLayerId, isNull);
    });
  });

  testWidgets('loadTemplate(-1) creates pure white blank canvas and preserves templates',
      (tester) async {
    bool isAllSolidColor(Uint8List rgba, int argb) {
      final a = (argb >> 24) & 0xFF;
      final r = (argb >> 16) & 0xFF;
      final g = (argb >> 8) & 0xFF;
      final b = argb & 0xFF;
      for (var i = 0; i < rgba.length; i += 4) {
        if (rgba[i] != r ||
            rgba[i + 1] != g ||
            rgba[i + 2] != b ||
            rgba[i + 3] != a) {
          return false;
        }
      }
      return true;
    }

    final ctrl = MobileStudioController(persistent: false);
    ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
    addTearDown(ctrl.dispose);

    await tester.runAsync(() async {
      final panelWhite =
          ctrl.artwork.profile.colors.ink(ctrl.artwork.profile.colors.lightInk);

      await ctrl.loadTemplate(0);
      expect(ctrl.artwork.templateId, 0);
      expect(ctrl.artwork.name, mobileTemplates.first.title);
      expect(isAllSolidColor(ctrl.composedRgba!, 0xFFFFFFFF), isFalse);

      await ctrl.addTextLayer(text: '模板测试文字');
      await ctrl.setBrightness(20);
      expect(ctrl.artwork.layers.length, 1);

      await ctrl.loadTemplate(-1);
      expect(ctrl.artwork.templateId, -1);
      expect(ctrl.artwork.name, '空白画布');
      expect(ctrl.artwork.sourceBytes, isNull);
      expect(ctrl.artwork.layers, isEmpty);
      expect(ctrl.selectedLayerId, isNull);
      expect(ctrl.artwork.brightness, 0);
      expect(ctrl.artwork.contrast, 0);
      expect(ctrl.artwork.saturation, 0);
      expect(ctrl.artwork.detailBoost, isFalse);
      expect(ctrl.composedRgba, isNotNull);
      expect(ctrl.previewRgba, isNotNull);
      expect(isAllSolidColor(ctrl.composedRgba!, 0xFFFFFFFF), isTrue);
      expect(isAllSolidColor(ctrl.previewRgba!, panelWhite), isTrue);

      final roundtrip = MobileArtwork.fromJson(ctrl.artwork.toJson());
      expect(roundtrip.templateId, -1);
      expect(roundtrip.layers, isEmpty);

      await ctrl.undo();
      expect(ctrl.artwork.templateId, 0);
      expect(ctrl.artwork.layers.length, 1);
      expect(isAllSolidColor(ctrl.composedRgba!, 0xFFFFFFFF), isFalse);

      await ctrl.redo();
      expect(ctrl.artwork.templateId, -1);
      expect(ctrl.artwork.layers, isEmpty);
      expect(isAllSolidColor(ctrl.composedRgba!, 0xFFFFFFFF), isTrue);
      expect(isAllSolidColor(ctrl.previewRgba!, panelWhite), isTrue);

      for (final tpl in mobileTemplates) {
        await ctrl.loadTemplate(tpl.id);
        expect(ctrl.artwork.templateId, tpl.id);
        expect(ctrl.artwork.name, tpl.title);
        expect(ctrl.artwork.sourceBytes, isNull);
        expect(ctrl.artwork.layers, isEmpty);
        expect(ctrl.composedRgba, isNotNull);
        expect(isAllSolidColor(ctrl.composedRgba!, 0xFFFFFFFF), isFalse);
      }
    });
  });

  testWidgets('tapping 新建画布 opens blank canvas instead of template',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    _pinZh(tester);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建画布'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();

    expect(find.text('空白画布 · 未保存'), findsOneWidget);
    expect(find.textContaining('林间小屋'), findsNothing);
  });
}
