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

typedef MobileSourceDecoder = Future<ui.Image> Function(MobileArtwork artwork);

typedef MobileFrameQuantizer = Future<Uint8List> Function(
  Uint8List rgba,
  DisplayProfile profile,
  Dither dither,
  double brightness,
  double contrast,
  double saturation,
  bool detailBoost,
);

typedef _RenderedFrame = ({
  Uint8List rgba,
  DisplayProfile profile,
  int revision,
});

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

Future<Uint8List> _defaultQuantize(
  Uint8List rgba,
  DisplayProfile profile,
  Dither dither,
  double brightness,
  double contrast,
  double saturation,
  bool detailBoost,
) =>
    compute(_quantizeTask, (
      rgba,
      profile,
      dither,
      brightness,
      contrast,
      saturation,
      detailBoost,
    ));

/// Software-side scan stays unfiltered so name-only old firmware is not dropped
/// by a system `withServices` constraint.
const bool mobileBleScanUsesSystemServiceFilter = false;

final _inkFrameNameBoundary =
    RegExp(r'^InkFrame(?:[-_]|$)', caseSensitive: false);

String _bleUuid(String uuid) => BleUuidParser.string(uuid);

bool _advertisesInkFrameService(BleDevice d) {
  final advertised = d.services.map(_bleUuid).toSet();
  return advertised.contains(_bleUuid(MobileBleTransport.otaServiceUuid)) ||
      advertised.contains(_bleUuid(MobileBleTransport.imgServiceUuid));
}

bool inkFrameNameMatches(String? name) =>
    _inkFrameNameBoundary.hasMatch((name ?? '').trim());

bool isInkFrameBleDevice(BleDevice d) =>
    _advertisesInkFrameService(d) || inkFrameNameMatches(d.name);

bool _hasCompleteGattService(
  List<BleService> services,
  String serviceUuid,
  String ctrlUuid,
  String dataUuid,
) {
  final wantService = _bleUuid(serviceUuid);
  final wantCtrl = _bleUuid(ctrlUuid);
  final wantData = _bleUuid(dataUuid);
  return services.any((service) {
    if (_bleUuid(service.uuid) != wantService) return false;
    final ids = service.characteristics.map((c) => _bleUuid(c.uuid)).toSet();
    return ids.contains(wantCtrl) && ids.contains(wantData);
  });
}

/// Identity is confirmed only after GATT discovery. Advertised names are hints.
bool supportsInkFrameGatt(List<BleService> services) =>
    _hasCompleteGattService(
      services,
      MobileBleTransport.otaServiceUuid,
      MobileBleTransport.otaCtrlUuid,
      MobileBleTransport.otaDataUuid,
    ) ||
    _hasCompleteGattService(
      services,
      MobileBleTransport.imgServiceUuid,
      MobileBleTransport.imgCtrlUuid,
      MobileBleTransport.imgDataUuid,
    );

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
  final MobileSourceDecoder _sourceDecoder;
  final MobileFrameQuantizer _quantizer;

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
  int _sourceSeq = 0;
  int _decodedSourceSeq = -1;
  int _loadSeq = 0;
  Future<ui.Image?>? _activeDecode;
  int _activeDecodeSeq = -1;

  Uint8List? composedRgba;
  Uint8List? previewRgba;
  DisplayProfile? _renderedProfile;
  int _editRevision = 0;
  int _dirtyRevision = 0;
  int _renderedRevision = -1;
  Future<void>? _activeRender;
  int _activeRenderRevision = -1;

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

  MobileStudioController({
    this.persistent = true,
    WorksStore? store,
    MobileSourceDecoder? sourceDecoder,
    MobileFrameQuantizer? quantizer,
  })  : _store = store,
        _sourceDecoder = sourceDecoder ?? decodeMobileSourceImage,
        _quantizer = quantizer ?? _defaultQuantize;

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
  DisplayProfile? get renderedProfile => _renderedProfile;
  bool get isPreviewFresh =>
      previewRgba != null &&
      _renderedRevision == _editRevision &&
      _renderedProfile == artwork.profile;

  MobileTextLayer? get selectedLayer {
    if (selectedLayerId == null) return null;
    for (final layer in artwork.layers) {
      if (layer.id == selectedLayerId) return layer;
    }
    return null;
  }

  Future<void> initialize() async {
    final loadSeq = _loadSeq;
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    settings = await _store!.loadSettings();
    savedWorks = await _store!.listWorks();
    if (_disposed) return;
    if (loadSeq != _loadSeq) {
      _safeNotify();
      return;
    }
    await _decodeAndRender(recordUndo: false);
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _loadSeq++;
    _sourceSeq++;
    _renderSeq++;
    _undoGroupTimer?.cancel();
    _connSub?.cancel();
    _decodedSource?.dispose();
    _decodedSource = null;
    _decodedSourceSeq = -1;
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

  void _markSourceChanged() {
    _sourceSeq++;
    _editRevision++;
    _dirtyRevision++;
    _decodedSource?.dispose();
    _decodedSource = null;
    _decodedSourceSeq = -1;
  }

  static bool _hasSameVisualState(MobileArtwork a, MobileArtwork b) {
    if (a.profile != b.profile ||
        a.dither != b.dither ||
        a.ditherEnabled != b.ditherEnabled ||
        a.fitMode != b.fitMode ||
        a.rotationTurns != b.rotationTurns ||
        a.angle != b.angle ||
        a.flipX != b.flipX ||
        a.flipY != b.flipY ||
        a.zoom != b.zoom ||
        a.pan != b.pan ||
        a.brightness != b.brightness ||
        a.contrast != b.contrast ||
        a.saturation != b.saturation ||
        a.detailBoost != b.detailBoost ||
        a.templateId != b.templateId ||
        a.sourceBytes != b.sourceBytes ||
        a.layers.length != b.layers.length) {
      return false;
    }
    for (var i = 0; i < a.layers.length; i++) {
      final la = a.layers[i];
      final lb = b.layers[i];
      if (la.id != lb.id ||
          la.text != lb.text ||
          la.x != lb.x ||
          la.y != lb.y ||
          la.fontSize != lb.fontSize ||
          la.color != lb.color ||
          la.bold != lb.bold ||
          la.align != lb.align ||
          la.visible != lb.visible) {
        return false;
      }
    }
    return true;
  }

  Future<ui.Image?> _ensureDecodedSource(
    int sourceSeq,
    MobileArtwork snapshot,
  ) async {
    if (_decodedSource != null && _decodedSourceSeq == sourceSeq) {
      return _decodedSource;
    }
    if (_activeDecode != null && _activeDecodeSeq == sourceSeq) {
      return _activeDecode;
    }
    final future = _runDecode(sourceSeq, snapshot);
    _activeDecode = future;
    _activeDecodeSeq = sourceSeq;
    try {
      return await future;
    } finally {
      if (identical(_activeDecode, future)) {
        _activeDecode = null;
        _activeDecodeSeq = -1;
      }
    }
  }

  Future<ui.Image?> _runDecode(int sourceSeq, MobileArtwork snapshot) async {
    final ui.Image decoded;
    try {
      decoded = await _sourceDecoder(snapshot);
    } catch (_) {
      if (_disposed || sourceSeq != _sourceSeq) {
        return null;
      }
      rethrow;
    }
    if (_disposed || sourceSeq != _sourceSeq) {
      decoded.dispose();
      return null;
    }
    _decodedSource?.dispose();
    _decodedSource = decoded;
    _decodedSourceSeq = sourceSeq;
    return decoded;
  }

  Future<void> undo() async {
    if (!canUndo) return;
    final current = artwork;
    _redoStack.add(current.copy());
    final previous = _undoStack.removeLast();
    final sourceChanged = previous.sourceBytes != current.sourceBytes ||
        previous.templateId != current.templateId;
    final visualChanged =
        sourceChanged || !_hasSameVisualState(previous, current);
    artwork = previous;
    _lastUndoGroup = null;
    if (selectedLayerId != null && selectedLayer == null) {
      selectedLayerId = null;
    }
    _dirtyRevision++;
    hasUnsavedChanges = true;
    if (sourceChanged) {
      _loadSeq++;
      _markSourceChanged();
      await _decodeAndRender(recordUndo: false);
    } else if (visualChanged) {
      _editRevision++;
      await recomputePreview();
    } else {
      _safeNotify();
    }
  }

  Future<void> redo() async {
    if (!canRedo) return;
    final current = artwork;
    _undoStack.add(current.copy());
    final next = _redoStack.removeLast();
    final sourceChanged = next.sourceBytes != current.sourceBytes ||
        next.templateId != current.templateId;
    final visualChanged = sourceChanged || !_hasSameVisualState(next, current);
    artwork = next;
    _lastUndoGroup = null;
    if (selectedLayerId != null && selectedLayer == null) {
      selectedLayerId = null;
    }
    _dirtyRevision++;
    hasUnsavedChanges = true;
    if (sourceChanged) {
      _loadSeq++;
      _markSourceChanged();
      await _decodeAndRender(recordUndo: false);
    } else if (visualChanged) {
      _editRevision++;
      await recomputePreview();
    } else {
      _safeNotify();
    }
  }

  Future<void> _decodeAndRender({bool recordUndo = false}) async {
    if (recordUndo) _pushUndo();
    final sourceSeq = _sourceSeq;
    final snapshot = artwork.copy();
    final decoded = await _ensureDecodedSource(sourceSeq, snapshot);
    if (_disposed || decoded == null || sourceSeq != _sourceSeq) return;
    if (isPreviewFresh) return;
    if (_activeRender != null && _activeRenderRevision == _editRevision) {
      await _activeRender;
      return;
    }
    await recomputePreview();
  }

  Future<void> loadImage(Uint8List bytes, {String? name}) async {
    _pushUndo();
    _loadSeq++;
    _markSourceChanged();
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
    _loadSeq++;
    _markSourceChanged();
    if (templateId < 0) {
      artwork = MobileArtwork(
        name: t('空白画布'),
        profile: artwork.profile,
        dither: artwork.dither,
        ditherEnabled: artwork.ditherEnabled,
        fitMode: MobileFitMode.contain,
        brightness: 0,
        contrast: 0,
        saturation: 0,
        detailBoost: false,
        templateId: -1,
        sourceBytes: null,
      );
    } else {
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
    }
    selectedLayerId = null;
    hasUnsavedChanges = true;
    await _decodeAndRender(recordUndo: false);
  }

  Future<void> loadSavedWork(SavedWorkEntry entry) async {
    final loadSeq = ++_loadSeq;
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    final loaded = await _store!.loadWork(entry.id);
    if (_disposed || loadSeq != _loadSeq) return;
    if (loaded == null) {
      throw StateError(t('作品文件不存在或已损坏'));
    }
    _undoStack.clear();
    _redoStack.clear();
    _lastUndoGroup = null;
    _markSourceChanged();
    artwork = loaded;
    selectedLayerId = null;
    hasUnsavedChanges = false;
    await _decodeAndRender(recordUndo: false);
  }

  Future<_RenderedFrame> _ensureLatestFrame() async {
    while (true) {
      if (_disposed) {
        throw StateError('编辑器已关闭');
      }
      if (isPreviewFresh) {
        return (
          rgba: previewRgba!,
          profile: _renderedProfile!,
          revision: _renderedRevision,
        );
      }
      final active = _activeRender;
      if (active != null && _activeRenderRevision == _editRevision) {
        await active;
        continue;
      }
      final targetRevision = _editRevision;
      await recomputePreview();
      if (_disposed) {
        throw StateError('编辑器已关闭');
      }
      if (!isPreviewFresh &&
          _editRevision == targetRevision &&
          _activeRender == null) {
        throw StateError('无法生成预览像素数据');
      }
    }
  }

  Future<Uint8List> _encodePng(Uint8List rgba, DisplayProfile profile) async {
    final img = await rgbaToUiImage(rgba, profile.width, profile.height);
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw StateError(t('PNG 编码失败'));
      return bd.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  Future<Uint8List> exportPreviewPngBytes() async {
    final frame = await _ensureLatestFrame();
    return _encodePng(frame.rgba, frame.profile);
  }

  Future<SavedWorkEntry> saveCurrentWork({
    String? name,
    bool asNew = false,
  }) async {
    _store ??= persistent
        ? await WorksStore.openDefault()
        : WorksStore(inMemory: true);
    final frame = await _ensureLatestFrame();
    if (asNew) {
      artwork.id = 'work_${DateTime.now().microsecondsSinceEpoch}';
      _dirtyRevision++;
      hasUnsavedChanges = true;
    }
    final trimmedName = name?.trim();
    if (trimmedName != null &&
        trimmedName.isNotEmpty &&
        trimmedName != artwork.name) {
      artwork.name = trimmedName;
      _dirtyRevision++;
      hasUnsavedChanges = true;
    }
    // Capture metadata snapshot and dirty revision together with the rendered frame.
    final snapshot = artwork.copy();
    final savedDirtyRevision = _dirtyRevision;
    final pngBytes = await _encodePng(frame.rgba, frame.profile);
    if (_disposed) {
      throw StateError('编辑器已关闭');
    }
    final entry = await _store!.saveWork(snapshot, pngBytes);
    if (_disposed) return entry;
    if (artwork.id == snapshot.id && _dirtyRevision == savedDirtyRevision) {
      artwork.updatedAt = entry.updatedAt;
    }
    final works = await _store!.listWorks();
    if (_disposed) return entry;
    savedWorks = works;
    if (_dirtyRevision == savedDirtyRevision) {
      hasUnsavedChanges = false;
    }
    _safeNotify();
    return entry;
  }

  Future<void> renameWork(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || _store == null) return;
    await _store!.updateWorkMetadata(id, name: trimmed);
    if (_disposed) return;
    if (artwork.id == id && artwork.name != trimmed) {
      artwork.name = trimmed;
      _dirtyRevision++;
    }
    final works = await _store!.listWorks();
    if (_disposed) return;
    savedWorks = works;
    _safeNotify();
  }

  Future<void> toggleWorkStar(String id) async {
    if (_store == null) return;
    final idx = savedWorks.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final nextStar = !savedWorks[idx].starred;
    await _store!.updateWorkMetadata(id, starred: nextStar);
    if (_disposed) return;
    if (artwork.id == id && artwork.starred != nextStar) {
      artwork.starred = nextStar;
      _dirtyRevision++;
    }
    final works = await _store!.listWorks();
    if (_disposed) return;
    savedWorks = works;
    _safeNotify();
  }

  Future<void> deleteWork(String id) async {
    if (_store == null) return;
    await _store!.deleteWork(id);
    if (_disposed) return;
    final works = await _store!.listWorks();
    if (_disposed) return;
    savedWorks = works;
    _safeNotify();
  }

  Future<void> _onVisualEdited() {
    _editRevision++;
    _dirtyRevision++;
    hasUnsavedChanges = true;
    return recomputePreview();
  }

  Future<void> recomputePreview() async {
    final seq = ++_renderSeq;
    final editRevision = _editRevision;
    final sourceSeq = _sourceSeq;
    final snapshot = artwork.copy();
    rendering = true;
    _safeNotify();

    final task = _performRender(seq, editRevision, sourceSeq, snapshot);
    _activeRender = task;
    _activeRenderRevision = editRevision;
    try {
      await task;
    } finally {
      if (identical(_activeRender, task)) {
        _activeRender = null;
        _activeRenderRevision = -1;
      }
      if (seq == _renderSeq) {
        rendering = false;
        _safeNotify();
      }
    }
  }

  Future<void> _performRender(
    int seq,
    int editRevision,
    int sourceSeq,
    MobileArtwork snapshot,
  ) async {
    final source = await _ensureDecodedSource(sourceSeq, snapshot);
    if (_disposed ||
        source == null ||
        seq != _renderSeq ||
        sourceSeq != _sourceSeq) {
      return;
    }

    final composedImg = composeMobileArtwork(snapshot, source);
    ByteData? bd;
    try {
      bd = await composedImg.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      composedImg.dispose();
    }
    if (bd == null ||
        _disposed ||
        seq != _renderSeq ||
        sourceSeq != _sourceSeq) {
      return;
    }

    final rawRgba = bd.buffer.asUint8List();
    final quantized = await _quantizer(
      rawRgba,
      snapshot.profile,
      snapshot.effectiveDither,
      snapshot.brightness,
      snapshot.contrast,
      snapshot.saturation,
      snapshot.detailBoost,
    );
    if (_disposed || seq != _renderSeq || sourceSeq != _sourceSeq) {
      return;
    }

    composedRgba = rawRgba;
    previewRgba = quantized;
    _renderedProfile = snapshot.profile;
    _renderedRevision = editRevision;
  }

  // Transform & color controls
  Future<void> setFitMode(MobileFitMode mode) async {
    if (artwork.fitMode == mode) return;
    _pushUndo();
    artwork.fitMode = mode;
    artwork.zoom = 1.0;
    artwork.pan = Offset.zero;
    await _onVisualEdited();
  }

  Future<void> rotateQuarterTurns(int delta) async {
    _pushUndo();
    artwork.rotationTurns = (artwork.rotationTurns + delta) % 4;
    if (artwork.rotationTurns < 0) artwork.rotationTurns += 4;
    await _onVisualEdited();
  }

  Future<void> setFineAngle(double degrees) async {
    _pushUndo(group: 'angle');
    artwork.angle = degrees.clamp(-45.0, 45.0);
    await _onVisualEdited();
  }

  Future<void> toggleFlipX() async {
    _pushUndo();
    artwork.flipX = !artwork.flipX;
    artwork.pan = Offset(-artwork.pan.dx, artwork.pan.dy);
    await _onVisualEdited();
  }

  Future<void> toggleFlipY() async {
    _pushUndo();
    artwork.flipY = !artwork.flipY;
    artwork.pan = Offset(artwork.pan.dx, -artwork.pan.dy);
    await _onVisualEdited();
  }

  Future<void> setZoom(double value) async {
    _pushUndo(group: 'zoom');
    artwork.zoom = value.clamp(0.4, 4.0);
    await _onVisualEdited();
  }

  Future<void> panBy(Offset canvasDelta) async {
    final src = _decodedSource;
    if (src == null || _decodedSourceSeq != _sourceSeq) return;
    _pushUndo(group: 'pan');
    final srcSize = Size(src.width.toDouble(), src.height.toDouble());
    artwork.movePan(srcSize, artwork.pan + canvasDelta);
    await _onVisualEdited();
  }

  Future<void> resetTransform() async {
    _pushUndo();
    artwork.resetTransform();
    await _onVisualEdited();
  }

  Future<void> setBrightness(double value) async {
    _pushUndo(group: 'brightness');
    artwork.brightness = value.clamp(-80.0, 80.0);
    await _onVisualEdited();
  }

  Future<void> setContrast(double value) async {
    _pushUndo(group: 'contrast');
    artwork.contrast = value.clamp(-80.0, 80.0);
    await _onVisualEdited();
  }

  Future<void> setSaturation(double value) async {
    _pushUndo(group: 'saturation');
    artwork.saturation = value.clamp(-80.0, 80.0);
    await _onVisualEdited();
  }

  Future<void> setDetailBoost(bool value) async {
    _pushUndo();
    artwork.detailBoost = value;
    await _onVisualEdited();
  }

  Future<void> resetColorAdjustments() async {
    _pushUndo();
    artwork.resetColorAdjustments();
    await _onVisualEdited();
  }

  Future<void> setDither(Dither next) async {
    if (!artwork.profile.colors.methods.contains(next)) return;
    _pushUndo();
    artwork.dither = next;
    artwork.ditherEnabled = next != Dither.none;
    await _onVisualEdited();
  }

  Future<void> setDitherEnabled(bool enabled) async {
    _pushUndo();
    artwork.ditherEnabled = enabled;
    if (enabled && artwork.dither == Dither.none) {
      artwork.dither = Dither.floyd;
    }
    await _onVisualEdited();
  }

  Future<void> setDisplayProfile(DisplayProfile profile) async {
    if (artwork.profile == profile) return;
    _pushUndo();
    artwork.switchProfile(profile);
    await _onVisualEdited();
  }

  Future<void> renameCurrentArtwork(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == artwork.name) return;
    _pushUndo();
    artwork.name = trimmed;
    _dirtyRevision++;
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
    await _onVisualEdited();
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
    await _onVisualEdited();
  }

  Future<void> moveTextLayer(String id, Offset canvasDelta) async {
    final idx = artwork.layers.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _pushUndo(group: 'move_$id');
    final layer = artwork.layers[idx];
    layer.x += canvasDelta.dx;
    layer.y += canvasDelta.dy;
    layer.constrain(artwork.canvasSize);
    await _onVisualEdited();
  }

  Future<void> deleteTextLayer(String id) async {
    final idx = artwork.layers.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _pushUndo();
    artwork.layers.removeAt(idx);
    if (selectedLayerId == id) selectedLayerId = null;
    await _onVisualEdited();
  }

  // BLE scanning & device connection
  void considerScannedDevice(BleDevice d) {
    if (!isInkFrameBleDevice(d)) return;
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
  }

  Future<void> startScan() async {
    if (scanning) return;
    scanning = true;
    scannedDevices
      ..clear()
      ..addAll([if (connectedDevice != null) connectedDevice!]);
    _safeNotify();

    StreamSubscription<BleDevice>? sub;
    try {
      sub = UniversalBle.scanStream.listen(considerScannedDevice);

      // Keep the OS scan unfiltered; old firmware may advertise only a name.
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
        if (!isInkFrameBleDevice(device)) {
          throw StateError('不是 InkFrame 候选设备');
        }
        if (connectedDevice != null) {
          await _connSub?.cancel();
          _connSub = null;
          await UniversalBle.disconnect(connectedDevice!.deviceId);
        }
        await UniversalBle.connect(device.deviceId);
        final services = await UniversalBle.discoverServices(device.deviceId);
        if (!supportsInkFrameGatt(services)) {
          await UniversalBle.disconnect(device.deviceId);
          throw FormatException('设备不兼容：未发现完整的 InkFrame GATT 服务');
        }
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

  @visibleForTesting
  Future<Uint8List> encodeCurrentFrameForPrint() async {
    final frame = await _ensureLatestFrame();
    return encodePanelFrame(frame.profile,frame.rgba);
  }

  // Image transfer
  Future<void> sendToInkFrame() async {
    if (connectedDevice == null) {
      throw StateError(t('请先在设备页连接 InkFrame BLE 设备'));
    }
    final target=connectedDevice!;
    final profile=artwork.profile;
    if(deviceModel!=profile.colors.id){
      throw StateError(t('作品与设备的屏幕型号不一致'));
    }
    if (transferring) return;

    transferring = true;
    transferProgress = 0;
    transferStatus = t('正在编码图像…');
    _safeNotify();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: false);
    try {
      final frame=await _ensureLatestFrame();
      if(frame.profile!=profile || target!=connectedDevice){
        throw StateError(t('作品与设备的屏幕型号不一致'));
      }
      final encoded = encodePanelFrame(profile,frame.rgba);

      await raw.prepare();
      final bleImg = BleImageTransport(raw);
      _activeImgTransport = bleImg;

      await bleImg.sendFrame(
        encodedBytes: encoded,
        bwrPlanes: profile==DisplayProfile.c3,
        width:profile.width,
        height:profile.height,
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
    if (ifwBytes == null) {
      throw StateError(t('请先选择 .ifw 升级包'));
    }
    if (otaBusy) return;

    otaBusy = true;
    otaProgress = 0;
    otaStatus = (publicKeyPem != null && publicKeyPem!.trim().isNotEmpty)
        ? t('校验 .ifw 签名与兼容性…')
        : t('校验 .ifw 完整性与兼容性…');
    _safeNotify();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: true);
    try {
      final expectedModel = parseAdvertisedModel(connectedDevice);
      if(expectedModel==null)throw StateError(t('未上报'));
      final verifier = (publicKeyPem != null && publicKeyPem!.trim().isNotEmpty)
          ? EcdsaP256Verifier.fromPem(publicKeyPem!)
          : null;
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
