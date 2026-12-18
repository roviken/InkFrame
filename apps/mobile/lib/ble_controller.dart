import 'dart:async';
import 'dart:ui' as ui;

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:ota_package/ota_package.dart';
import 'package:universal_ble/universal_ble.dart';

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
    _sub = UniversalBle.characteristicValueStream(deviceId, _ctrl, serviceId: _svc)
        .listen((bytes) {
      try {
        if (isOta) {
          _otaCtrl.add(OtaCtrlFrame.decode(bytes));
        } else {
          _imgCtrl.add(ImgCtrlFrame.decode(bytes));
        }
      } catch (_) {}
    });
  }

  @override
  Stream<ImgCtrlFrame> get controlStream => _imgCtrl.stream;

  Stream<OtaCtrlFrame> get otaControlStream => _otaCtrl.stream;

  @override
  Future<void> sendControl(Uint8List frameBytes) =>
      UniversalBle.write(deviceId, _svc, _ctrl, frameBytes, withoutResponse: false);

  @override
  Future<void> sendData(Uint8List frameBytes) =>
      UniversalBle.write(deviceId, _svc, _data, frameBytes, withoutResponse: true);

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
  Future<void> sendControl(Uint8List frameBytes) => inner.sendControl(frameBytes);

  @override
  Future<void> sendData(Uint8List frameBytes) => inner.sendData(frameBytes);
}

class MobileStudioController extends ChangeNotifier {
  final List<BleDevice> scannedDevices = [];
  BleDevice? connectedDevice;
  bool scanning = false;
  bool autoConnect = true;

  // Editor state
  Uint8List? importedImageBytes;
  Uint8List? previewRgba;
  Dither dither = Dither.values.first;
  double contrast = 0.72;
  bool detailBoost = true;
  bool ditherEnabled = true;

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

  Future<void> startScan() async {
    if (scanning) return;
    scanning = true;
    scannedDevices.clear();
    notifyListeners();

    StreamSubscription<BleDevice>? sub;
    try {
      sub = UniversalBle.scanStream.listen((d) {
        final name = d.name ?? '';
        if (name.isEmpty) return;
        if (!scannedDevices.any((x) => x.deviceId == d.deviceId)) {
          scannedDevices.add(d);
          notifyListeners();
        }
      });
      await UniversalBle.startScan();
      await Future.delayed(const Duration(seconds: 4));
      await UniversalBle.stopScan();
    } finally {
      await sub?.cancel();
      scanning = false;
      notifyListeners();
    }
  }

  Future<void> toggleConnect(BleDevice device) async {
    if (connectedDevice?.deviceId == device.deviceId) {
      await UniversalBle.disconnect(device.deviceId);
      connectedDevice = null;
    } else {
      if (connectedDevice != null) {
        await UniversalBle.disconnect(connectedDevice!.deviceId);
      }
      await UniversalBle.connect(device.deviceId);
      await UniversalBle.discoverServices(device.deviceId);
      connectedDevice = device;
    }
    notifyListeners();
  }

  Future<void> loadImage(Uint8List bytes) async {
    importedImageBytes = bytes;
    await recomputePreview();
  }

  Future<void> recomputePreview() async {
    if (importedImageBytes == null) return;
    final codec = await ui.instantiateImageCodec(
      importedImageBytes!,
      targetWidth: 400,
      targetHeight: 300,
    );
    final frame = await codec.getNextFrame();
    final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    if (bd == null) return;

    final rgba = bd.buffer.asUint8List();
    final mode = ditherEnabled ? dither : Dither.none;
    previewRgba = convertFrame(rgba, DisplayProfile.c4, mode);
    notifyListeners();
  }

  Uint8List _defaultPatternRgba() {
    final rgba = Uint8List(400 * 300 * 4);
    for (var y = 0; y < 300; y++) {
      for (var x = 0; x < 400; x++) {
        final i = (y * 400 + x) * 4;
        if (y < 100) {
          rgba[i] = 0xfa; rgba[i + 1] = 0xf7; rgba[i + 2] = 0xe8;
        } else if (y < 200) {
          rgba[i] = 0xf2; rgba[i + 1] = 0xc7; rgba[i + 2] = 0x2b;
        } else {
          rgba[i] = 0xde; rgba[i + 1] = 0x38; rgba[i + 2] = 0x32;
        }
        rgba[i + 3] = 0xff;
      }
    }
    return convertFrame(rgba, DisplayProfile.c4, dither);
  }

  Future<void> sendToInkFrame() async {
    if (connectedDevice == null) {
      throw StateError('请先在设备页连接 InkFrame BLE 设备');
    }
    if (transferring) return;

    transferring = true;
    transferProgress = 0;
    transferStatus = '正在编码四色图像 (30,000 Bytes)…';
    notifyListeners();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: false);
    try {
      final quantized = previewRgba ?? _defaultPatternRgba();
      final encoded = encodeJd79668Bwry(quantized);

      await raw.prepare();
      final bleImg = BleImageTransport(raw);
      _activeImgTransport = bleImg;

      await bleImg.sendFrame(
        encodedBytes: encoded,
        onProgress: (sent, total) {
          transferProgress = sent / total;
          transferStatus = '已发送 $sent / $total Bytes';
          notifyListeners();
        },
        onRefreshing: () {
          transferProgress = 1.0;
          transferStatus = '传输完成，正在刷新墨水屏…';
          notifyListeners();
        },
      );
      transferStatus = '墨水屏刷新完成';
    } finally {
      _activeImgTransport = null;
      transferring = false;
      await raw.dispose();
      notifyListeners();
    }
  }

  void cancelImageSend() => _activeImgTransport?.requestAbort();

  void setAutoConnect(bool value) {
    autoConnect = value;
    notifyListeners();
  }

  void setIfwPackage(Uint8List bytes, String fileName) {
    ifwBytes = bytes;
    ifwFileName = fileName;
    notifyListeners();
  }

  void setPublicKey(String pem) {
    publicKeyPem = pem;
    notifyListeners();
  }

  Future<void> startOtaUpgrade() async {
    if (connectedDevice == null) {
      throw StateError('请先连接 InkFrame BLE 设备');
    }
    if (ifwBytes == null || publicKeyPem == null) {
      throw StateError('请先选择 .ifw 升级包和验签公钥 (.pem)');
    }
    if (otaBusy) return;

    otaBusy = true;
    otaProgress = 0;
    otaStatus = '校验 .ifw 签名与兼容性…';
    notifyListeners();

    final raw = MobileBleTransport(connectedDevice!.deviceId, isOta: true);
    try {
      final verifier = EcdsaP256Verifier.fromPem(publicKeyPem!);
      final pkg = IfwPackage.parseAndVerify(
        ifwBytes!,
        verifier: verifier,
        expectedModel: 'C4',
        maxPartitionBytes: 1728 * 1024,
      );

      await raw.prepare();
      final bleOta = BleOtaTransport(_OtaAdapter(raw));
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
          otaProgress = sent / total;
          otaStatus = 'BLE OTA 传输中 ($sent / $total B)';
          notifyListeners();
        },
      );

      otaStatus = '设备端校验并切换启动分区…';
      notifyListeners();
      await bleOta.verifyAndCommit();
      otaProgress = 1.0;
      otaStatus = '升级至 v${pkg.manifest.firmwareVersion} 成功，设备即将重启';
    } finally {
      otaBusy = false;
      await raw.dispose();
      notifyListeners();
    }
  }
}
