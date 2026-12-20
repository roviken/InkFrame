import 'dart:io';

import 'package:file_selector/file_selector.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/screens/editor_screen.dart';
import 'package:inkframe_mobile/storage/png_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final samplePng = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2]);
  const testChannel = MethodChannel('inkframe/export_test');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, null);
  });

  test('sanitizePngFileName normalizes names and prevents invalid paths', () {
    expect(sanitizePngFileName('日落海报'), '日落海报.png');
    expect(sanitizePngFileName('poster.png'), 'poster.png');
    expect(sanitizePngFileName('POSTER.PNG'), 'POSTER.PNG');
    expect(sanitizePngFileName('  a/b\\c:d*e?"f<g>|h  '), 'a_b_c_d_e__f_g__h.png');
    expect(sanitizePngFileName('   '), 'inkframe_export.png');
    expect(sanitizePngFileName('...'), 'inkframe_export.png');
    expect(sanitizePngFileName('.png'), 'inkframe_export.png');
    expect(sanitizePngFileName('v1.2'), 'v1.2.png');
  });

  test('exportPng rejects empty bytes before touching platform channel', () async {
    var called = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, (_) async {
      called = true;
      return {'status': 'saved'};
    });

    const exporter = PngExporter(
      platform: TargetPlatform.android,
      channel: testChannel,
    );

    expect(
      () => exporter.exportPng(bytes: Uint8List(0), suggestedName: 'empty'),
      throwsA(isA<PngExportException>()),
    );
    expect(called, isFalse);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('native export on ${platform.name}', () {
      test('saves via inkframe/export without calling desktop picker', () async {
        MethodCall? captured;
        var desktopPickerCalled = false;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (call) async {
          captured = call;
          return {'status': 'saved', 'path': '自定义名称.png'};
        });

        final exporter = PngExporter(
          platform: platform,
          channel: testChannel,
          saveLocationPicker: ({
            required suggestedName,
            required acceptedTypeGroups,
          }) async {
            desktopPickerCalled = true;
            return null;
          },
        );

        final result = await exporter.exportPng(
          bytes: samplePng,
          suggestedName: '测试/作品',
        );

        expect(desktopPickerCalled, isFalse);
        expect(captured?.method, 'savePng');
        final args = captured?.arguments as Map<Object?, Object?>;
        expect(args['fileName'], '测试_作品.png');
        expect(args['bytes'], samplePng);
        expect(result.isSaved, isTrue);
        expect(result.location, '自定义名称.png');
      });

      test('falls back to sanitized fileName when native path is omitted',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async {
          return {'status': 'saved'};
        });

        final exporter = PngExporter(
          platform: platform,
          channel: testChannel,
        );

        final result = await exporter.exportPng(
          bytes: samplePng,
          suggestedName: '山水画',
        );

        expect(result.isSaved, isTrue);
        expect(result.location, '山水画.png');
      });

      test('treats cancelled map, null and CANCELLED code as cancelled',
          () async {
        final exporter = PngExporter(
          platform: platform,
          channel: testChannel,
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async {
          return {'status': 'cancelled'};
        });
        expect(
          (await exporter.exportPng(bytes: samplePng, suggestedName: 'a'))
              .isCancelled,
          isTrue,
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async => null);
        expect(
          (await exporter.exportPng(bytes: samplePng, suggestedName: 'a'))
              .isCancelled,
          isTrue,
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async {
          throw PlatformException(code: 'CANCELLED');
        });
        expect(
          (await exporter.exportPng(bytes: samplePng, suggestedName: 'a'))
              .isCancelled,
          isTrue,
        );
      });

      test('maps PlatformException, MissingPluginException and error payloads',
          () async {
        final exporter = PngExporter(
          platform: platform,
          channel: testChannel,
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async {
          throw PlatformException(code: 'EXPORT_FAILED', message: '存储空间不足');
        });
        await expectLater(
          () => exporter.exportPng(bytes: samplePng, suggestedName: 'a'),
          throwsA(
            isA<PngExportException>().having((e) => e.message, 'msg', '存储空间不足'),
          ),
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async {
          return {'status': 'error', 'message': '写入失败'};
        });
        await expectLater(
          () => exporter.exportPng(bytes: samplePng, suggestedName: 'a'),
          throwsA(
            isA<PngExportException>().having((e) => e.message, 'msg', '写入失败'),
          ),
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (_) async => 'unexpected');
        await expectLater(
          () => exporter.exportPng(bytes: samplePng, suggestedName: 'a'),
          throwsA(
            isA<PngExportException>()
                .having((e) => e.message, 'msg', '导出返回结果异常'),
          ),
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, null);
        await expectLater(
          () => exporter.exportPng(bytes: samplePng, suggestedName: 'a'),
          throwsA(
            isA<PngExportException>()
                .having((e) => e.message, 'msg', contains('暂不支持导出 PNG')),
          ),
        );
      });
    });
  }

  test('desktop export handles save, cancel and cleans up temp file on error',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('inkframe_export_t_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    final outPath = '${tmpDir.path}/result.png';
    final savedExporter = PngExporter(
      platform: TargetPlatform.windows,
      saveLocationPicker: ({
        required suggestedName,
        required acceptedTypeGroups,
      }) async {
        expect(suggestedName, '桌面导出.png');
        return FileSaveLocation(outPath);
      },
    );
    final saved = await savedExporter.exportPng(
      bytes: samplePng,
      suggestedName: '桌面导出',
    );
    expect(saved.isSaved, isTrue);
    expect(saved.location, outPath);
    expect(await File(outPath).readAsBytes(), samplePng);
    expect(
      tmpDir.listSync().where((e) => e.path.endsWith('.tmp')),
      isEmpty,
    );

    final cancelledExporter = PngExporter(
      platform: TargetPlatform.windows,
      saveLocationPicker: ({
        required suggestedName,
        required acceptedTypeGroups,
      }) async =>
          null,
    );
    final cancelled = await cancelledExporter.exportPng(
      bytes: samplePng,
      suggestedName: '桌面导出',
    );
    expect(cancelled.isCancelled, isTrue);

    final failingTargetDir = Directory('${tmpDir.path}/cannot_overwrite_dir');
    await failingTargetDir.create();
    final failingExporter = PngExporter(
      platform: TargetPlatform.windows,
      saveLocationPicker: ({
        required suggestedName,
        required acceptedTypeGroups,
      }) async =>
          FileSaveLocation(failingTargetDir.path),
    );
    await expectLater(
      () => failingExporter.exportPng(
        bytes: samplePng,
        suggestedName: '覆盖目录失败',
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      tmpDir.listSync().where((e) => e.path.endsWith('.tmp')),
      isEmpty,
    );
  });

  group('EditorScreen export PNG feedback', () {
    Future<List<String>> pumpEditorAndTapExport(
      WidgetTester tester, {
      required TargetPlatform platform,
      required Future<Object?> Function(MethodCall call) handler,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(testChannel, handler);

      final ctrl = MobileStudioController(persistent: false);
      ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
      addTearDown(ctrl.dispose);

      await tester.runAsync(() => ctrl.initialize());

      final toasts = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            ctrl: ctrl,
            onPickImage: () {},
            onToast: toasts.add,
            exporter: PngExporter(platform: platform, channel: testChannel),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('导出 PNG'), 120);
      await tester.ensureVisible(find.text('导出 PNG'));
      await tester.pump();
      await tester.tap(find.text('导出 PNG'));
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (toasts.isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      return toasts;
    }

    testWidgets('shows saved path toast on Android success', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final toasts = await pumpEditorAndTapExport(
        tester,
        platform: TargetPlatform.android,
        handler: (_) async => {'status': 'saved', 'path': '墨水屏作品.png'},
      );
      expect(toasts, ['已导出 PNG 到 墨水屏作品.png']);
    });

    testWidgets('shows friendly cancel toast on iOS cancellation',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final toasts = await pumpEditorAndTapExport(
        tester,
        platform: TargetPlatform.iOS,
        handler: (_) async => {'status': 'cancelled'},
      );
      expect(toasts, ['已取消导出']);
    });

    testWidgets('shows explicit error toast on Android failure',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final toasts = await pumpEditorAndTapExport(
        tester,
        platform: TargetPlatform.android,
        handler: (_) async =>
            throw PlatformException(code: 'EXPORT_FAILED', message: '写入权限不足'),
      );
      expect(toasts, ['导出失败: 写入权限不足']);
    });
  });
}
