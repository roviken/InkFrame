import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:ota_package/ota_package.dart';
import 'package:universal_ble/universal_ble.dart';

import 'i18n/mobile_language.dart';
import 'models/artwork.dart';
import 'storage/works_store.dart';

typedef _QuantizeRequest = (
  Uint8List rgba,
  DisplayProfile profile,
  Dither dither,
  double brightness,
  double contrast,
  double saturation,
  bool detailBoost,
);

Uint8List _quantizeTask(_QuantizeRequest req) {
  final (rgba, profile, dither, brightness, contrast, saturation, detailBoost) =
      req;
  final source = detailBoost
      ? applyMobileDetailBoost(rgba, profile.width, profile.height)
      : rgba;
  return convertFrame(
    source,
    profile,
    dither,
    brightness: brightness,
    contrast: contrast,
    saturation: saturation,
  );
}

bool isInkFrameBleDevice(BleDevice d) =>
    d.services.contains(MobileBleTransport.otaServiceUuid) ||
    d.services.contains(MobileBleTransport.imgServiceUuid) ||
    RegExp(r'^InkFrame(?:[-_]|$)', caseSensitive: false).hasMatch(d.name ?? '');

String? parseAdvertisedModel(BleDevice? d) =>
    RegExp(r'^InkFrame-([A-Za-z0-9]+)-[0-9a-fA-F]{8}$')
        .firstMatch(d?.name ?? '')
        ?.group(1);

class MobileBleTransport implements ImageTransport {
  static const imgServiceUuid = '0100494e-4b46-5241-4d45-000200000000';
  static const imgCtrlUuid = '0100494e-4b46-5241-4d45-000200000001';
  static const imgDataUuid = '0100494e-4b46-5241-4d45-000200000002';

  static const otaServiceUuid = '0100494e-4b46-5241-4d45-000100000000';
  static const otaCtrlUuid = '0100494e-4b46-5241-4d45-000100000001';
  static const otaDataUuid = '0100494e-4b46-5241-4d45-000100000002';

  final String deviceId;
  final bool isOta;
  final _imgCtrl = StreamController<ImgCtrlFrame>.broadcast();
  final _otaCtrl = StreamController<OtaCtrlFrame>.broadcast();
  StreamSubscription<Uint8List>? _sub;

  MobileBleTransport(this.deviceId, {this.isOta = false});

  String get _svc => isOta ? otaServiceUuid : imgServiceUuid;
  String get _ctrl => isOta ? otaCtrlUuid : imgCtrlUuid;
  String get _data => isOta ? otaDataUuid : imgDataUuid;

  Future<void> prepare() async {
    await UniversalBle.discoverServices(deviceId);
    try {
      await UniversalBle.requestMtu(deviceId, 512);
    } catch (_) {}
    await UniversalBle.subscribeIndications(deviceId, _svc, _ctrl);
    await _sub?.cancel();
    _sub = UniversalBle.characteristicValueStream(
      deviceId,
      _ctrl,
      serviceId: _svc,
    ).listen((bytes) {
      try {
        if (isOta) {
          if (!_otaCtrl.isClosed) _otaCtrl.add(OtaCtrlFrame.decode(bytes));
        } else {
          if (!_imgCtrl.isClosed) _imgCtrl.add(ImgCtrlFrame.decode(bytes));
        }
      } catch (_) {}
    });
  }

  @override
  Stream<ImgCtrlFrame> get controlStream => _imgCtrl.stream;

  Stream<OtaCtrlFrame> get otaControlStream => _otaCtrl.stream;

  @override
  Future<void> sendControl(Uint8List frameBytes) =>
      UniversalBle.write(deviceId, _svc, _ctrl, frameBytes,
          withoutResponse: false);

  @override
  Future<void> sendData(Uint8List frameBytes) =>
      UniversalBle.write(deviceId, _svc, _data, frameBytes,
          withoutResponse: true);

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _imgCtrl.close();
    await _otaCtrl.close();
  }
}

class _OtaAdapter implements OtaTransport {
  final MobileBleTransport inner;
  _OtaAdapter(this.inner);

  @override
  Stream<OtaCtrlFrame> get controlStream => inner.otaControlStream;

  @override
  Future<void> sendControl(Uint8List frameBytes) =>
      inner.sendControl(frameBytes);

  @override
  Future<void> sendData(Uint8List frameBytes) => inner.sendData(frameBytes);
}

class MobileStudioController extends ChangeNotifier {
  WorksStore? _store;
  final bool persistent;

  // BLE state
  final List<BleDevice> scannedDevices = [];
  BleDevice? connectedDevice;
  String? connectedFirmwareVersion;
  bool scanning = false;
  bool connecting = false;
  MobileSettings settings = const MobileSettings();
  List<Locale> systemLocales = ui.PlatformDispatcher.instance.locales;
  StreamSubscription<bool>? _connSub;

  // Editor state
  MobileArtwork artwork = MobileArtwork(
    name: mobileTemplates.first.title,
    templateId: 0,
  );
  ui.Image? _decodedSource;
  Uint8List? composedRgba;
  Uint8List? previewRgba;
  String? selectedLayerId;
  bool hasUnsavedChanges = false;
  bool rendering = false;
  int _renderSeq = 0;

  // Undo / Redo
  final List<MobileArtwork> _undoStack = [];
  final List<MobileArtwork> _redoStack = [];
  String? _lastUndoGroup;
  Timer? _undoGroupTimer;

  // Works library
  List<SavedWorkEntry> savedWorks = [];

  // Transfer & OTA state
  bool transferring = false;
  double transferProgress = 0;
  String transferStatus = '';
  BleImageTransport? _activeImgTransport;

  Uint8List? ifwBytes;
  String ifwFileName = '';
  String? publicKeyPem;
  double otaProgress = 0;
  String otaStatus = '';
  bool otaBusy = false;
  BleOtaTransport? _activeOtaTransport;
  bool _disposed = false;

  MobileStudioController({this.persistent = true, WorksStore? store})
      : _store = store;

  bool get autoConnect => settings.autoConnect;
  bool get darkTheme => settings.darkTheme;
  String get languagePreference =>
      MobileLanguagePreference.parse(settings.language).storageValue;
  MobileLanguage get resolvedLanguage =>
      MobileLanguage.resolve(settings.language, systemLocales);
  String t(String key, [Object? first, Object? second]) =>
      resolvedLanguage.text(key, first, second);
  String localizeError(Object error) {
    var message = error.toString();
    const prefix = 'Bad state: ';
    if (message.startsWith(prefix)) {
      message = message.substring(prefix.length);
    }
    return t(message);
  }

  Dither get dither => artwork.dither;
  double get contrast => artwork.contrast;
  bool get detailBoost => artwork.detailBoost;
  bool get ditherEnabled => artwork.ditherEnabled;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  String? get deviceModel => parseAdvertisedModel(connectedDevice);

  MobileTextLayer? get selectedLayer {
    if (selectedLayerId == null) return null;
    for (final layer in artwork.layers) {
      if (layer.id == selectedLayerId) return layer;
    }
    return null;
  }

  Future<void> initialize() async {
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    settings = await _store!.loadSettings();
    savedWorks = await _store!.listWorks();
    await _decodeAndRender(recordUndo: false);
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _undoGroupTimer?.cancel();
    _connSub?.cancel();
    _decodedSource?.dispose();
    _decodedSource = null;
    super.dispose();
  }

  void _pushUndo({String? group}) {
    if (group != null && group == _lastUndoGroup && _undoStack.isNotEmpty) {
      _undoGroupTimer?.cancel();
      _undoGroupTimer = Timer(
        const Duration(milliseconds: 500),
        () => _lastUndoGroup = null,
      );
      return;
    }
    _lastUndoGroup = group;
    _undoGroupTimer?.cancel();
    if (group != null) {
      _undoGroupTimer = Timer(
        const Duration(milliseconds: 500),
        () => _lastUndoGroup = null,
      );
    }
    _undoStack.add(artwork.copy());
    if (_undoStack.length > 40) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  Future<void> undo() async {
    if (!canUndo) return;
    _redoStack.add(artwork.copy());
    final previous = _undoStack.removeLast();
    final sourceChanged = previous.sourceBytes != artwork.sourceBytes ||
        previous.templateId != artwork.templateId;
    artwork = previous;
    _lastUndoGroup = null;
    if (selectedLayerId != null && selectedLayer == null) {
      selectedLayerId = null;
    }
    hasUnsavedChanges = true;
    if (sourceChanged) {
      await _decodeAndRender(recordUndo: false);
    } else {
      await recomputePreview();
    }
  }

  Future<void> redo() async {
    if (!canRedo) return;
    _undoStack.add(artwork.copy());
    final next = _redoStack.removeLast();
    final sourceChanged = next.sourceBytes != artwork.sourceBytes ||
        next.templateId != artwork.templateId;
    artwork = next;
    _lastUndoGroup = null;
    if (selectedLayerId != null && selectedLayer == null) {
      selectedLayerId = null;
    }
    hasUnsavedChanges = true;
    if (sourceChanged) {
      await _decodeAndRender(recordUndo: false);
    } else {
      await recomputePreview();
    }
  }

  Future<void> _decodeAndRender({bool recordUndo = false}) async {
    if (recordUndo) _pushUndo();
    final nextSource = await decodeMobileSourceImage(artwork);
    if (_disposed) {
      nextSource.dispose();
      return;
    }
    _decodedSource?.dispose();
    _decodedSource = nextSource;
    await recomputePreview();
  }

  Future<void> loadImage(Uint8List bytes, {String? name}) async {
    _pushUndo();
    artwork = MobileArtwork(
      name: (name != null && name.trim().isNotEmpty) ? name.trim() : t('照片创作'),
      profile: artwork.profile,
      dither: artwork.dither,
      ditherEnabled: artwork.ditherEnabled,
      fitMode: artwork.fitMode,
      contrast: artwork.contrast,
      saturation: artwork.saturation,
      detailBoost: artwork.detailBoost,
      templateId: null,
      sourceBytes: bytes,
    );
    selectedLayerId = null;
    hasUnsavedChanges = true;
    await _decodeAndRender(recordUndo: false);
  }

  Future<void> loadTemplate(int templateId) async {
    _pushUndo();
    final spec = mobileTemplates.firstWhere(
      (t) => t.id == templateId,
      orElse: () => mobileTemplates.first,
    );
    artwork = MobileArtwork(
      name: t(spec.title),
      profile: artwork.profile,
      dither: artwork.dither,
      ditherEnabled: artwork.ditherEnabled,
      fitMode: MobileFitMode.contain,
      contrast: 8,
      saturation: 0,
      detailBoost: false,
      templateId: spec.id,
      sourceBytes: null,
    );
    selectedLayerId = null;
    hasUnsavedChanges = true;
    await _decodeAndRender(recordUndo: false);
  }

  Future<void> loadSavedWork(SavedWorkEntry entry) async {
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    final loaded = await _store!.loadWork(entry.id);
    if (loaded == null) {
      throw StateError(t('作品文件不存在或已损坏'));
    }
    _undoStack.clear();
    _redoStack.clear();
    _lastUndoGroup = null;
    artwork = loaded;
    selectedLayerId = null;
    hasUnsavedChanges = false;
    await _decodeAndRender(recordUndo: false);
  }

  Future<Uint8List> exportPreviewPngBytes() async {
    if (previewRgba == null) {
      await recomputePreview();
    }
    final rgba = previewRgba;
    if (rgba == null) {
      throw StateError(t('尚未生成可导出的预览画面'));
    }
    final img = await rgbaToUiImage(
      rgba,
      artwork.profile.width,
      artwork.profile.height,
    );
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw StateError(t('PNG 编码失败'));
      return bd.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  Future<SavedWorkEntry> saveCurrentWork({
    String? name,
    bool asNew = false,
  }) async {
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    if (asNew) {
      artwork.id = 'work_${DateTime.now().microsecondsSinceEpoch}';
    }
    if (name != null && name.trim().isNotEmpty) {
      artwork.name = name.trim();
    }
    final pngBytes = await exportPreviewPngBytes();
    final entry = await _store!.saveWork(artwork, pngBytes);
    savedWorks = await _store!.listWorks();
    hasUnsavedChanges = false;
    _safeNotify();
    return entry;
  }

  Future<void> renameWork(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || _store == null) return;
    await _store!.updateWorkMetadata(id, name: trimmed);
    if (artwork.id == id) {
      artwork.name = trimmed;
    }
    savedWorks = await _store!.listWorks();
    _safeNotify();
  }

  Future<void> toggleWorkStar(String id) async {
    if (_store == null) return;
    final idx = savedWorks.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final nextStar = !savedWorks[idx].starred;
    await _store!.updateWorkMetadata(id, starred: nextStar);
    if (artwork.id == id) {
      artwork.starred = nextStar;
    }
    savedWorks = await _store!.listWorks();
    _safeNotify();
  }

  Future<void> deleteWork(String id) async {
    if (_store == null) return;
    await _store!.deleteWork(id);
    savedWorks = await _store!.listWorks();
    _safeNotify();
  }

  Future<void> recomputePreview() async {
    final seq = ++_renderSeq;
    rendering = true;
    _safeNotify();

    try {
      _decodedSource ??= await decodeMobileSourceImage(artwork);
      if (_disposed || seq != _renderSeq) return;

      final composedImg = composeMobileArtwork(artwork, _decodedSource!);
      ByteData? bd;
      try {
        bd = await composedImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        composedImg.dispose();
      }
      if (bd == null || _disposed || seq != _renderSeq) return;

      final rawRgba = bd.buffer.asUint8List();
      final quantized = await compute(_quantizeTask, (
        rawRgba,
        artwork.profile,
        artwork.effectiveDither,
        artwork.brightness,
        artwork.contrast,
        artwork.saturation,
        artwork.detailBoost,
      ));
      if (_disposed || seq != _renderSeq) return;

      composedRgba = rawRgba;
      previewRgba = quantized;
    } finally {
      if (seq == _renderSeq) {
        rendering = false;
        _safeNotify();
      }
    }
  }

  // Transform & color controls
  Future<void> setFitMode(MobileFitMode mode) async {
    if (artwork.fitMode == mode) return;
    _pushUndo();
    artwork.fitMode = mode;
    artwork.zoom = 1.0;
    artwork.pan = Offset.zero;
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> rotateQuarterTurns(int delta) async {
    _pushUndo();
    artwork.rotationTurns = (artwork.rotationTurns + delta) % 4;
    if (artwork.rotationTurns < 0) artwork.rotationTurns += 4;
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setFineAngle(double degrees) async {
    _pushUndo(group: 'angle');
    artwork.angle = degrees.clamp(-45.0, 45.0);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> toggleFlipX() async {
    _pushUndo();
    artwork.flipX = !artwork.flipX;
    artwork.pan = Offset(-artwork.pan.dx, artwork.pan.dy);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> toggleFlipY() async {
    _pushUndo();
    artwork.flipY = !artwork.flipY;
    artwork.pan = Offset(artwork.pan.dx, -artwork.pan.dy);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setZoom(double value) async {
    _pushUndo(group: 'zoom');
    artwork.zoom = value.clamp(0.4, 4.0);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> panBy(Offset canvasDelta) async {
    final src = _decodedSource;
    if (src == null) return;
    _pushUndo(group: 'pan');
    final srcSize = Size(src.width.toDouble(), src.height.toDouble());
    artwork.movePan(srcSize, artwork.pan + canvasDelta);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> resetTransform() async {
    _pushUndo();
    artwork.resetTransform();
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setBrightness(double value) async {
    _pushUndo(group: 'brightness');
    artwork.brightness = value.clamp(-80.0, 80.0);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setContrast(double value) async {
    _pushUndo(group: 'contrast');
    artwork.contrast = value.clamp(-80.0, 80.0);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setSaturation(double value) async {
    _pushUndo(group: 'saturation');
    artwork.saturation = value.clamp(-80.0, 80.0);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setDetailBoost(bool value) async {
    _pushUndo();
    artwork.detailBoost = value;
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> resetColorAdjustments() async {
    _pushUndo();
    artwork.resetColorAdjustments();
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setDither(Dither next) async {
    if (!artwork.profile.colors.methods.contains(next)) return;
    _pushUndo();
    artwork.dither = next;
    artwork.ditherEnabled = next != Dither.none;
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setDitherEnabled(bool enabled) async {
    _pushUndo();
    artwork.ditherEnabled = enabled;
    if (enabled && artwork.dither == Dither.none) {
      artwork.dither = Dither.floyd;
    }
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> setDisplayProfile(DisplayProfile profile) async {
    if (artwork.profile == profile) return;
    _pushUndo();
    artwork.switchProfile(profile);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> renameCurrentArtwork(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _pushUndo();
    artwork.name = trimmed;
    hasUnsavedChanges = true;
    _safeNotify();
  }

  // Text layer actions
  void selectLayer(String? id) {
    if (selectedLayerId == id) return;
    selectedLayerId = id;
    _safeNotify();
  }

  Future<MobileTextLayer> addTextLayer({
    required String text,
    double fontSize = 28,
    int color = 0xFF171717,
    bool bold = true,
    int align = 1,
  }) async {
    _pushUndo();
    final layer = MobileTextLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      text: text.trim(),
      x: artwork.canvasCenter.dx,
      y: artwork.canvasCenter.dy,
      fontSize: fontSize,
      color: color,
      bold: bold,
      align: align,
    )..constrain(artwork.canvasSize);
    artwork.layers.add(layer);
    selectedLayerId = layer.id;
    hasUnsavedChanges = true;
    await recomputePreview();
    return layer;
  }

  Future<void> updateTextLayer(
    String id, {
    String? text,
    double? fontSize,
    int? color,
    bool? bold,
    int? align,
    bool? visible,
  }) async {
    final idx = artwork.layers.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _pushUndo(group: 'layer_$id');
    final layer = artwork.layers[idx];
    if (text != null) layer.text = text;
    if (fontSize != null) layer.fontSize = fontSize;
    if (color != null) layer.color = color;
    if (bold != null) layer.bold = bold;
    if (align != null) layer.align = align;
    if (visible != null) layer.visible = visible;
    layer.constrain(artwork.canvasSize);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> moveTextLayer(String id, Offset canvasDelta) async {
    final idx = artwork.layers.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _pushUndo(group: 'move_$id');
    final layer = artwork.layers[idx];
    layer.x += canvasDelta.dx;
    layer.y += canvasDelta.dy;
    layer.constrain(artwork.canvasSize);
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  Future<void> deleteTextLayer(String id) async {
    final idx = artwork.layers.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _pushUndo();
    artwork.layers.removeAt(idx);
    if (selectedLayerId == id) selectedLayerId = null;
    hasUnsavedChanges = true;
    await recomputePreview();
  }

  // BLE scanning & device connection
  Future<void> startScan() async {
    if (scanning) return;
    scanning = true;
    scannedDevices
      ..clear()
      ..addAll([if (connectedDevice != null) connectedDevice!]);
    _safeNotify();

    StreamSubscription<BleDevice>? sub;
    try {
      sub = UniversalBle.scanStream.listen((d) {
        final name = d.name ?? '';
        if (name.isEmpty && !isInkFrameBleDevice(d)) return;
        final existingIdx =
            scannedDevices.indexWhere((x) => x.deviceId == d.deviceId);
        if (existingIdx < 0) {
          scannedDevices.add(d);
        } else {
          scannedDevices[existingIdx] = d;
        }
        scannedDevices.sort((a, b) {
          final aInk = isInkFrameBleDevice(a) ? 0 : 1;
          final bInk = isInkFrameBleDevice(b) ? 0 : 1;
          if (aInk != bInk) return aInk - bInk;
          return (b.rssi ?? -999).compareTo(a.rssi ?? -999);
        });
        _safeNotify();
      });

      await UniversalBle.startScan();
      await Future.delayed(const Duration(seconds: 4));
      await UniversalBle.stopScan();

      if (autoConnect &&
          connectedDevice == null &&
          settings.lastDeviceId != null) {
        for (final d in scannedDevices) {
          if (d.deviceId == settings.lastDeviceId) {
            await toggleConnect(d);
            break;
          }
        }
      }
    } finally {
      await sub?.cancel();
      scanning = false;
      _safeNotify();
    }
  }

  Future<void> toggleConnect(BleDevice device) async {
    if (connecting) return;
    connecting = true;
    _safeNotify();
    try {
      if (connectedDevice?.deviceId == device.deviceId) {
        await _connSub?.cancel();
        _connSub = null;
        await UniversalBle.disconnect(device.deviceId);
        connectedDevice = null;
        connectedFirmwareVersion = null;
      } else {
        if (connectedDevice != null) {
          await _connSub?.cancel();
          _connSub = null;
          await UniversalBle.disconnect(connectedDevice!.deviceId);
        }
        await UniversalBle.connect(device.deviceId);
        final services = await UniversalBle.discoverServices(device.deviceId);
        String? version;
        if (services.any((s) =>
            s.uuid == BleUuidParser.string('180a') &&
            s.characteristics
                .any((c) => c.uuid == BleUuidParser.string('2a26')))) {
          try {
            final bytes = await UniversalBle.read(
              device.deviceId,
              '180a',
              '2a26',
              timeout: const Duration(seconds: 3),
            );
            final text = utf8.decode(bytes).trim();
            if (text.isNotEmpty) version = text;
          } catch (_) {}
        }
        await _connSub?.cancel();
        _connSub = UniversalBle.connectionStream(device.deviceId).listen((up) {
          if (!up && connectedDevice?.deviceId == device.deviceId) {
            connectedDevice = null;
            connectedFirmwareVersion = null;
            _safeNotify();
          }
        });
        connectedDevice = device;
        connectedFirmwareVersion = version;
        await _updateSettings(settings.copyWith(lastDeviceId: device.deviceId));
      }
    } finally {
      connecting = false;
      _safeNotify();
    }
  }

  Future<void> _updateSettings(MobileSettings next) async {
    settings = next;
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    await _store!.saveSettings(next);
  }

  Future<void> setAutoConnect(bool value) async {
    await _updateSettings(settings.copyWith(autoConnect: value));
    _safeNotify();
  }

  Future<void> setDarkTheme(bool value) async {
    await _updateSettings(settings.copyWith(darkTheme: value));
    _safeNotify();
  }

  Future<void> setLanguage(String value) async {
    final next = MobileLanguagePreference.parse(value).storageValue;
    await _updateSettings(settings.copyWith(language: next));
    _safeNotify();
  }

  void onSystemLocalesChanged(List<Locale>? locales) {
    final next = (locales == null || locales.isEmpty)
        ? ui.PlatformDispatcher.instance.locales
        : List<Locale>.from(locales);
    if (_sameLocales(systemLocales, next)) return;
    systemLocales = next;
    if (MobileLanguagePreference.parse(settings.language) ==
        MobileLanguagePreference.system) {
      _safeNotify();
    }
  }

  static bool _sameLocales(List<Locale> a, List<Locale> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> forgetSavedDevice() async {
    if (connectedDevice != null) {
      await toggleConnect(connectedDevice!);
    }
    await _updateSettings(settings.copyWith(clearLastDevice: true));
    _safeNotify();
  }

  // Image transfer
  Future<void> sendToInkFrame() async {
    if (connectedDevice == null) {
      throw StateError(t('请先在设备页连接 InkFrame BLE 设备'));
    }
    if (artwork.profile != DisplayProfile.c4) {
      throw StateError(
        t('当前预览配置 ({0}) 暂不支持硬件打印，请切换回四色 C4 后再试', artwork.profile.id),
      );
    }
    if (transferring) return;

    transferring = true;
    transferProgress = 0;
    transferStatus = t('正在生成并编码四色图像…');
    _safeNotify();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: false);
    try {
      if (previewRgba == null) {
        await recomputePreview();
      }
      final quantized = previewRgba;
      if (quantized == null) {
        throw StateError(t('无法生成预览像素数据'));
      }
      final encoded = encodeJd79668Bwry(
        quantized,
        width: artwork.profile.width,
        height: artwork.profile.height,
      );

      await raw.prepare();
      final bleImg = BleImageTransport(raw);
      _activeImgTransport = bleImg;

      await bleImg.sendFrame(
        encodedBytes: encoded,
        width: artwork.profile.width,
        height: artwork.profile.height,
        onProgress: (sent, total) {
          transferProgress = total > 0 ? sent / total : 0;
          transferStatus = t('已发送 {0} / {1} Bytes', sent, total);
          _safeNotify();
        },
        onRefreshing: () {
          transferProgress = 1.0;
          transferStatus = t('传输完成，正在刷新墨水屏…');
          _safeNotify();
        },
      );
      transferStatus = t('墨水屏刷新完成');
    } finally {
      _activeImgTransport = null;
      transferring = false;
      await raw.dispose();
      _safeNotify();
    }
  }

  void cancelImageSend() => _activeImgTransport?.requestAbort();

  // OTA
  void setIfwPackage(Uint8List bytes, String fileName) {
    ifwBytes = bytes;
    ifwFileName = fileName;
    otaProgress = 0;
    otaStatus = '';
    _safeNotify();
  }

  void setPublicKey(String pem) {
    publicKeyPem = pem;
    _safeNotify();
  }

  void cancelOtaUpgrade() => _activeOtaTransport?.requestAbort();

  Future<void> startOtaUpgrade() async {
    if (connectedDevice == null) {
      throw StateError(t('请先连接 InkFrame BLE 设备'));
    }
    if (ifwBytes == null || publicKeyPem == null) {
      throw StateError(t('请先选择 .ifw 升级包和验签公钥 (.pem)'));
    }
    if (otaBusy) return;

    otaBusy = true;
    otaProgress = 0;
    otaStatus = t('校验 .ifw 签名与兼容性…');
    _safeNotify();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: true);
    try {
      final expectedModel = parseAdvertisedModel(connectedDevice) ?? 'C4';
      final verifier = EcdsaP256Verifier.fromPem(publicKeyPem!);
      final pkg = IfwPackage.parseAndVerify(
        ifwBytes!,
        verifier: verifier,
        expectedModel: expectedModel,
        maxPartitionBytes: 1728 * 1024,
      );

      await raw.prepare();
      final bleOta = BleOtaTransport(_OtaAdapter(raw));
      _activeOtaTransport = bleOta;
      final session = await bleOta.begin(
        sessionId: DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
        totalSize: pkg.firmwareBytes.length,
        sha256Bytes: sha256Bytes(pkg.firmwareBytes),
        model: pkg.manifest.model,
        signatureBytes: pkg.signatureBytes,
      );

      await bleOta.transferFirmware(
        firmwareBytes: pkg.firmwareBytes,
        session: session,
        onProgress: (sent, total) {
          otaProgress = total > 0 ? sent / total : 0;
          otaStatus = t('BLE OTA 传输中 ({0} / {1} B)', sent, total);
          _safeNotify();
        },
      );

      otaStatus = t('设备端校验并切换启动分区…');
      _safeNotify();
      await bleOta.verifyAndCommit();
      otaProgress = 1.0;
      otaStatus = t('升级至 v{0} 成功，设备即将重启', pkg.manifest.firmwareVersion);
    } finally {
      _activeOtaTransport = null;
      otaBusy = false;
      await raw.dispose();
      _safeNotify();
    }
  }
}
