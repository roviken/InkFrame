import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/models/artwork.dart';
import 'package:inkframe_mobile/screens/editor_screen.dart';
import 'package:inkframe_mobile/storage/works_store.dart';

Uint8List _solidRgba(int width, int height, int r, int g, int b) {
  final out = Uint8List(width * height * 4);
  for (var i = 0; i < out.length; i += 4) {
    out[i] = r;
    out[i + 1] = g;
    out[i + 2] = b;
    out[i + 3] = 255;
  }
  return out;
}

Future<ui.Image> _solidImage(int width, int height, int r, int g, int b) {
  return rgbaToUiImage(_solidRgba(width, height, r, g, b), width, height);
}

Future<Uint8List> _decodePngFirstPixel(Uint8List pngBytes) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      final bd = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final rgba = bd!.buffer.asUint8List();
      return Uint8List.fromList(rgba.sublist(0, 4));
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class _DelayedWorksStore extends WorksStore {
  final Map<String, Future<MobileArtwork?> Function()> loaders;

  _DelayedWorksStore(this.loaders) : super(inMemory: true);

  @override
  Future<MobileArtwork?> loadWork(String id) async {
    final fn = loaders[id];
    if (fn != null) return fn();
    return super.loadWork(id);
  }
}

void main() {
  test('export, save, and print wait for latest frame after consecutive edits',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final slowFirstGate = Completer<void>();
    final slowFirstStarted = Completer<void>();
    var quantizeCalls = 0;

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (_) => _solidImage(400, 300, 255, 255, 255),
      quantizer: (
        rgba,
        profile,
        dither,
        brightness,
        contrast,
        saturation,
        detailBoost,
      ) async {
        quantizeCalls++;
        // Map brightness buckets to distinct C4 palette colors so output bytes
        // unambiguously identify which edit produced the frame.
        if (brightness == 15) {
          if (!slowFirstStarted.isCompleted) slowFirstStarted.complete();
          await slowFirstGate.future;
          return _solidRgba(profile.width, profile.height, 0xDE, 0x38, 0x32);
        }
        if (brightness == 60) {
          return _solidRgba(profile.width, profile.height, 0xF5, 0xCF, 0x46);
        }
        return _solidRgba(profile.width, profile.height, 0x17, 0x17, 0x17);
      },
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    expect(ctrl.isPreviewFresh, isTrue);
    expect(ctrl.previewRgba!.sublist(0, 3), [0x17, 0x17, 0x17]);

    // Fire consecutive edits without awaiting either one.
    final edit1 = ctrl.setBrightness(15);
    await slowFirstStarted.future;
    final edit2 = ctrl.setBrightness(60);

    // Immediately request export, save, and print encoding before edit1 completes.
    final exportFuture = ctrl.exportPreviewPngBytes();
    final saveFuture = ctrl.saveCurrentWork(name: '最新帧作品');
    final printFuture = ctrl.encodeCurrentFrameForPrint();

    // Release the stale edit1 AFTER edit2 has already been scheduled.
    slowFirstGate.complete();

    final exportedPng = await exportFuture;
    final savedEntry = await saveFuture;
    final printBytes = await printFuture;
    await edit1;
    await edit2;

    // Exported PNG must match brightness == 60 (yellow), not 0 (black) or 15 (red).
    final exportedPixel = await _decodePngFirstPixel(exportedPng);
    expect(exportedPixel.sublist(0, 3), [0xF5, 0xCF, 0x46]);

    // Saved work preview PNG must also match brightness == 60.
    final savedPixel = await _decodePngFirstPixel(savedEntry.previewPng!);
    expect(savedPixel.sublist(0, 3), [0xF5, 0xCF, 0x46]);
    expect(savedEntry.name, '最新帧作品');
    expect(ctrl.hasUnsavedChanges, isFalse);

    // Print frame bytes must match the latest brightness == 60 frame.
    final expectedPrintBytes = encodeJd79668Bwry(
      _solidRgba(
        DisplayProfile.c4.width,
        DisplayProfile.c4.height,
        0xF5,
        0xCF,
        0x46,
      ),
      width: DisplayProfile.c4.width,
      height: DisplayProfile.c4.height,
    );
    expect(printBytes, expectedPrintBytes);

    // Initial render + edit1 + edit2 (save/export/print reused edit2 without duplicating).
    expect(quantizeCalls, 3);
  });

  test('out-of-order source decode does not overwrite newer image', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final decodeA = Completer<ui.Image>();
    final decodeB = Completer<ui.Image>();
    final bytesA = Uint8List.fromList([1]);
    final bytesB = Uint8List.fromList([2]);
    final quantizeSources = <int>[];

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (art) {
        if (identical(art.sourceBytes, bytesA)) return decodeA.future;
        if (identical(art.sourceBytes, bytesB)) return decodeB.future;
        return _solidImage(400, 300, 0xFF, 0xFF, 0xFF);
      },
      quantizer: (
        rgba,
        profile,
        dither,
        brightness,
        contrast,
        saturation,
        detailBoost,
      ) async {
        // Echo source red channel so we can tell which decoded image was rendered.
        quantizeSources.add(rgba[0]);
        return _solidRgba(
            profile.width, profile.height, rgba[0], rgba[1], rgba[2]);
      },
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    quantizeSources.clear();

    // Load slow image A, then immediately load fast image B.
    final loadAFuture = ctrl.loadImage(bytesA, name: 'A');
    final loadBFuture = ctrl.loadImage(bytesB, name: 'B');

    final imgB = await _solidImage(400, 300, 0x22, 0xCC, 0x44);
    decodeB.complete(imgB);
    await loadBFuture;

    expect(ctrl.artwork.name, 'B');
    expect(ctrl.previewRgba!.sublist(0, 3), [0x22, 0xCC, 0x44]);
    expect(quantizeSources, [0x22]);

    // Complete stale decode A AFTER image B is already active and rendered.
    final imgA = await _solidImage(400, 300, 0xEE, 0x11, 0x11);
    decodeA.complete(imgA);
    await loadAFuture;

    expect(imgA.debugDisposed, isTrue);
    expect(imgB.debugDisposed, isFalse);
    expect(ctrl.artwork.name, 'B');
    expect(ctrl.previewRgba!.sublist(0, 3), [0x22, 0xCC, 0x44]);
    // Stale decode A must not trigger another quantize pass.
    expect(quantizeSources, [0x22]);
  });

  test('out-of-order loadSavedWork does not overwrite newer work', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final workAGate = Completer<MobileArtwork?>();
    final store = _DelayedWorksStore({
      'work_a': () => workAGate.future,
      'work_b': () async => MobileArtwork(
            id: 'work_b',
            name: '作品B',
            templateId: 1,
            contrast: 42,
          ),
    });

    final ctrl = MobileStudioController(
      persistent: false,
      store: store,
      sourceDecoder: (art) => _solidImage(
        400,
        300,
        art.templateId == 1 ? 0x11 : 0xEE,
        0x22,
        0x33,
      ),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          _solidRgba(profile.width, profile.height, rgba[0], rgba[1], rgba[2]),
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();

    final entryA = SavedWorkEntry(
      id: 'work_a',
      name: '作品A',
      profileId: DisplayProfile.c4.id,
      starred: false,
      updatedAt: DateTime(2026),
    );
    final entryB = SavedWorkEntry(
      id: 'work_b',
      name: '作品B',
      profileId: DisplayProfile.c4.id,
      starred: false,
      updatedAt: DateTime(2026),
    );

    final loadA = ctrl.loadSavedWork(entryA);
    final loadB = ctrl.loadSavedWork(entryB);
    await loadB;

    expect(ctrl.artwork.id, 'work_b');
    expect(ctrl.previewRgba!.sublist(0, 3), [0x11, 0x22, 0x33]);

    // Finish slow disk load for work A after work B is already loaded.
    workAGate.complete(
      MobileArtwork(
        id: 'work_a',
        name: '作品A',
        templateId: 0,
        contrast: 5,
      ),
    );
    await loadA;

    expect(ctrl.artwork.id, 'work_b');
    expect(ctrl.artwork.contrast, 42);
    expect(ctrl.previewRgba!.sublist(0, 3), [0x11, 0x22, 0x33]);
  });

  testWidgets('EditorScreen ignores out-of-order preview and composed decodes',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final previewFrame1 = _solidRgba(400, 300, 0x10, 0x10, 0x10);
    final previewFrame2 = _solidRgba(400, 300, 0xF0, 0xC0, 0x20);
    final composedFrame1 = _solidRgba(400, 300, 0x20, 0x20, 0x20);
    final composedFrame2 = _solidRgba(400, 300, 0x30, 0xD0, 0x40);

    final p1Completer = Completer<ui.Image>();
    final p2Completer = Completer<ui.Image>();
    final c1Completer = Completer<ui.Image>();
    final c2Completer = Completer<ui.Image>();

    late ui.Image p1Img;
    late ui.Image p2Img;
    late ui.Image c1Img;
    late ui.Image c2Img;

    await tester.runAsync(() async {
      p1Img = await _solidImage(400, 300, 0x10, 0x10, 0x10);
      p2Img = await _solidImage(400, 300, 0xF0, 0xC0, 0x20);
      c1Img = await _solidImage(400, 300, 0x20, 0x20, 0x20);
      c2Img = await _solidImage(400, 300, 0x30, 0xD0, 0x40);
    });

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (_) => _solidImage(400, 300, 0xFF, 0xFF, 0xFF),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          rgba,
    );
    ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
    addTearDown(ctrl.dispose);

    ctrl.previewRgba = previewFrame1;
    ctrl.composedRgba = composedFrame1;

    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          ctrl: ctrl,
          onPickImage: () {},
          onToast: (_) {},
          rgbaDecoder: (rgba, width, height) {
            if (identical(rgba, previewFrame1)) return p1Completer.future;
            if (identical(rgba, previewFrame2)) return p2Completer.future;
            if (identical(rgba, composedFrame1)) return c1Completer.future;
            if (identical(rgba, composedFrame2)) return c2Completer.future;
            return rgbaToUiImage(rgba, width, height);
          },
        ),
      ),
    );

    // Emit newer frame 2 before frame 1 finishes decoding.
    ctrl.previewRgba = previewFrame2;
    ctrl.composedRgba = composedFrame2;
    // Trigger listener update.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ctrl.notifyListeners();
    await tester.pump();

    // Complete newer frame 2 first.
    p2Completer.complete(p2Img);
    c2Completer.complete(c2Img);
    await tester.pump();
    await tester.pump();

    final epaperRaw = tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(epaperRaw.image, p2Img), isTrue);

    // Now complete stale frame 1 late.
    p1Completer.complete(p1Img);
    c1Completer.complete(c1Img);
    await tester.pump();
    await tester.pump();

    final epaperRawAfter = tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(epaperRawAfter.image, p2Img), isTrue);
    expect(p1Img.debugDisposed, isTrue);
    expect(c1Img.debugDisposed, isTrue);
    expect(p2Img.debugDisposed, isFalse);
    expect(c2Img.debugDisposed, isFalse);

    // Switch to original view mode to verify composed image stayed on frame 2.
    await tester.tap(find.text('原图'));
    await tester.pump();
    final composedRaw = tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(composedRaw.image, c2Img), isTrue);
  });

  test('save preserves unsaved flag if edited during disk write', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final saveGate = Completer<void>();
    final saveStarted = Completer<void>();
    final store = _DelayedWorksStore({});

    final ctrl = MobileStudioController(
      persistent: false,
      store: _GateSaveStore(store, saveStarted, saveGate),
      sourceDecoder: (_) => _solidImage(400, 300, 0xFF, 0xFF, 0xFF),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          _solidRgba(
        profile.width,
        profile.height,
        brightness.round().clamp(0, 255),
        0x44,
        0x55,
      ),
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    await ctrl.setBrightness(10);
    expect(ctrl.hasUnsavedChanges, isTrue);

    final saveFuture = ctrl.saveCurrentWork(name: '并发编辑');
    await saveStarted.future;

    // Make another edit while save is writing to disk.
    await ctrl.setBrightness(50);
    saveGate.complete();
    await saveFuture;

    expect(ctrl.hasUnsavedChanges, isTrue);
  });

  test(
      'rename during suspended save keeps dirty flag, avoids re-render, and re-save persists new name',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final firstSaveGate = Completer<void>();
    final firstSaveStarted = Completer<void>();
    var saveCall = 0;
    var quantizeCalls = 0;
    final backingStore = WorksStore(inMemory: true);
    final store = _MultiGateSaveStore(backingStore, (callIndex) async {
      if (callIndex == 1) {
        if (!firstSaveStarted.isCompleted) firstSaveStarted.complete();
        await firstSaveGate.future;
      }
    });

    final ctrl = MobileStudioController(
      persistent: false,
      store: store,
      sourceDecoder: (_) => _solidImage(400, 300, 0xFF, 0xFF, 0xFF),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
          detailBoost) async {
        quantizeCalls++;
        final r = contrast.round().clamp(0, 255);
        return _solidRgba(profile.width, profile.height, r, 0x44, 0x88);
      },
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    await ctrl.setContrast(42);
    await ctrl.renameCurrentArtwork('旧名称');
    final quantizeCountBeforeSave = quantizeCalls;
    final oldTimestamp = DateTime(2020);
    ctrl.artwork.updatedAt = oldTimestamp;

    // Start first save and pause it inside disk write.
    final save1 = ctrl.saveCurrentWork();
    await firstSaveStarted.future;
    expect(saveCall, 0);
    saveCall++;

    // Rename while save1 is suspended on disk write.
    await ctrl.renameCurrentArtwork('新名称');
    expect(ctrl.hasUnsavedChanges, isTrue);
    expect(quantizeCalls, quantizeCountBeforeSave);

    // Completing save1 must NOT clear dirty flag or lose the new name.
    firstSaveGate.complete();
    final entry1 = await save1;
    expect(entry1.name, '旧名称');
    expect(ctrl.hasUnsavedChanges, isTrue);
    expect(ctrl.artwork.name, '新名称');
    expect(ctrl.artwork.updatedAt, oldTimestamp);

    // Saving again must persist the new name + matching image/params with no extra re-render.
    final entry2 = await ctrl.saveCurrentWork();
    expect(entry2.name, '新名称');
    expect(ctrl.hasUnsavedChanges, isFalse);
    expect(quantizeCalls, quantizeCountBeforeSave);

    final reloaded = await backingStore.loadWork(entry2.id);
    expect(reloaded, isNotNull);
    expect(reloaded!.name, '新名称');
    expect(reloaded.contrast, 42);
    final savedPx = await _decodePngFirstPixel(entry2.previewPng!);
    expect(savedPx.sublist(0, 3), [42, 0x44, 0x88]);

    // Undo and redo of pure rename must not trigger image re-render.
    await ctrl.undo();
    expect(ctrl.artwork.name, '旧名称');
    expect(ctrl.hasUnsavedChanges, isTrue);
    expect(quantizeCalls, quantizeCountBeforeSave);

    await ctrl.redo();
    expect(ctrl.artwork.name, '新名称');
    expect(ctrl.hasUnsavedChanges, isTrue);
    expect(quantizeCalls, quantizeCountBeforeSave);
  });

  test('stale source decode error is ignored and current decode error recovers',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final decodeA = Completer<ui.Image>();
    final decodeB = Completer<ui.Image>();
    final bytesA = Uint8List.fromList([10]);
    final bytesB = Uint8List.fromList([20]);
    final bytesCorrupt = Uint8List.fromList([99]);
    final bytesValid = Uint8List.fromList([30]);

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (art) {
        if (identical(art.sourceBytes, bytesA)) return decodeA.future;
        if (identical(art.sourceBytes, bytesB)) return decodeB.future;
        if (identical(art.sourceBytes, bytesCorrupt)) {
          return Future<ui.Image>.error(StateError('corrupt image'));
        }
        if (identical(art.sourceBytes, bytesValid)) {
          return _solidImage(400, 300, 0x33, 0xAA, 0x66);
        }
        return _solidImage(400, 300, 0xFF, 0xFF, 0xFF);
      },
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          _solidRgba(profile.width, profile.height, rgba[0], rgba[1], rgba[2]),
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();

    // Load A (will fail late), then immediately load B (succeeds).
    final loadA = ctrl.loadImage(bytesA, name: 'A');
    final loadB = ctrl.loadImage(bytesB, name: 'B');
    final imgB = await _solidImage(400, 300, 0x12, 0x34, 0x56);
    decodeB.complete(imgB);
    await loadB;

    // Stale decode A failing must not throw or disturb B.
    decodeA.completeError(StateError('stale decode failed'));
    await loadA;
    expect(ctrl.artwork.name, 'B');
    expect(ctrl.previewRgba!.sublist(0, 3), [0x12, 0x34, 0x56]);
    expect(ctrl.rendering, isFalse);

    // Current decode failure must propagate and leave controller recoverable.
    await expectLater(
      ctrl.loadImage(bytesCorrupt, name: 'Corrupt'),
      throwsA(isA<StateError>()),
    );
    expect(ctrl.rendering, isFalse);

    await ctrl.loadImage(bytesValid, name: 'Valid');
    expect(ctrl.artwork.name, 'Valid');
    expect(ctrl.previewRgba!.sublist(0, 3), [0x33, 0xAA, 0x66]);
    expect(ctrl.rendering, isFalse);
  });

  test('disposing controller during decode disposes late image without crash',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final decodeGate = Completer<ui.Image>();
    var notifications = 0;

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (_) => decodeGate.future,
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          rgba,
    );
    ctrl.addListener(() => notifications++);

    final initFuture = ctrl.initialize();
    await Future<void>.delayed(Duration.zero);
    final notificationsBeforeDispose = notifications;
    ctrl.dispose();

    final lateImg = await _solidImage(400, 300, 0xAA, 0xBB, 0xCC);
    decodeGate.complete(lateImg);
    await initFuture;

    expect(lateImg.debugDisposed, isTrue);
    expect(notifications, notificationsBeforeDispose);
  });

  testWidgets(
      'EditorScreen handles decode errors and ignores callbacks after dispose',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final toasts = <String>[];
    final frame1 = _solidRgba(400, 300, 0x11, 0x22, 0x33);
    final frame2 = _solidRgba(400, 300, 0x44, 0x55, 0x66);
    final composed2 = _solidRgba(400, 300, 0x44, 0x55, 0x66);
    final frame3 = _solidRgba(400, 300, 0x77, 0x88, 0x99);
    final f1Completer = Completer<ui.Image>();
    final f2Completer = Completer<ui.Image>();
    final c2Completer = Completer<ui.Image>();
    final f3Completer = Completer<ui.Image>();

    late ui.Image img2;
    late ui.Image cImg2;
    late ui.Image img3;
    await tester.runAsync(() async {
      img2 = await _solidImage(400, 300, 0x44, 0x55, 0x66);
      cImg2 = await _solidImage(400, 300, 0x44, 0x55, 0x66);
      img3 = await _solidImage(400, 300, 0x77, 0x88, 0x99);
    });

    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (_) => _solidImage(400, 300, 0xFF, 0xFF, 0xFF),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          rgba,
    );
    ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
    addTearDown(ctrl.dispose);

    ctrl.previewRgba = frame1;
    ctrl.composedRgba = frame1;

    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          ctrl: ctrl,
          onPickImage: () {},
          onToast: toasts.add,
          rgbaDecoder: (rgba, width, height) {
            if (identical(rgba, frame1)) return f1Completer.future;
            if (identical(rgba, frame2)) return f2Completer.future;
            if (identical(rgba, composed2)) return c2Completer.future;
            if (identical(rgba, frame3)) return f3Completer.future;
            return rgbaToUiImage(rgba, width, height);
          },
        ),
      ),
    );

    // Emit frame 2 while frame 1 is still decoding, then fail stale frame 1.
    ctrl.previewRgba = frame2;
    ctrl.composedRgba = composed2;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ctrl.notifyListeners();
    await tester.pump();

    f1Completer.completeError(StateError('stale decode error'));
    await tester.pump();
    expect(toasts, isEmpty);

    // Complete frame 2 successfully.
    f2Completer.complete(img2);
    c2Completer.complete(cImg2);
    await tester.pump();
    await tester.pump();
    expect(
      identical(tester.widget<RawImage>(find.byType(RawImage)).image, img2),
      isTrue,
    );

    // Emit frame 3, dispose EditorScreen before frame 3 completes, then resolve frame 3.
    ctrl.previewRgba = frame3;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ctrl.notifyListeners();
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    f3Completer.complete(img3);
    await tester.pump();

    expect(img3.debugDisposed, isTrue);
    expect(toasts, isEmpty);
  });

  test('export after profile switch waits for new profile frame', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final ctrl = MobileStudioController(
      persistent: false,
      sourceDecoder: (_) => _solidImage(400, 300, 0xFF, 0xFF, 0xFF),
      quantizer: (rgba, profile, dither, brightness, contrast, saturation,
              detailBoost) async =>
          profile == DisplayProfile.c3
              ? _solidRgba(profile.width, profile.height, 0xCC, 0x22, 0x22)
              : _solidRgba(profile.width, profile.height, 0x11, 0x11, 0x11),
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    expect(ctrl.renderedProfile, DisplayProfile.c4);

    final switchFuture = ctrl.setDisplayProfile(DisplayProfile.c3);
    final pngFuture = ctrl.exportPreviewPngBytes();
    final pngBytes = await pngFuture;
    await switchFuture;

    final px = await _decodePngFirstPixel(pngBytes);
    expect(ctrl.renderedProfile, DisplayProfile.c3);
    expect(px.sublist(0, 3), [0xCC, 0x22, 0x22]);
  });
}

class _MultiGateSaveStore extends WorksStore {
  final WorksStore inner;
  final Future<void> Function(int callIndex) beforeSave;
  int _calls = 0;

  _MultiGateSaveStore(this.inner, this.beforeSave) : super(inMemory: true);

  @override
  Future<SavedWorkEntry> saveWork(
    MobileArtwork art,
    Uint8List previewPng,
  ) async {
    _calls++;
    await beforeSave(_calls);
    return inner.saveWork(art, previewPng);
  }

  @override
  Future<List<SavedWorkEntry>> listWorks() => inner.listWorks();

  @override
  Future<MobileArtwork?> loadWork(String id) => inner.loadWork(id);
}

class _GateSaveStore extends WorksStore {
  final WorksStore inner;
  final Completer<void> started;
  final Completer<void> gate;

  _GateSaveStore(this.inner, this.started, this.gate) : super(inMemory: true);

  @override
  Future<SavedWorkEntry> saveWork(
    MobileArtwork art,
    Uint8List previewPng,
  ) async {
    if (!started.isCompleted) started.complete();
    await gate.future;
    return inner.saveWork(art, previewPng);
  }

  @override
  Future<List<SavedWorkEntry>> listWorks() => inner.listWorks();
}
