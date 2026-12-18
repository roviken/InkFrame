import 'dart:async';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:universal_ble/universal_ble.dart';

class RealBleImageTransport implements ImageTransport {
  static const String serviceUuid = '0100494e-4b46-5241-4d45-000200000000';
  static const String ctrlCharUuid = '0100494e-4b46-5241-4d45-000200000001';
  static const String dataCharUuid = '0100494e-4b46-5241-4d45-000200000002';

  final String deviceId;
  final _ctrlController = StreamController<ImgCtrlFrame>.broadcast();
  StreamSubscription<Uint8List>? _sub;

  RealBleImageTransport(this.deviceId);

  @override
  Stream<ImgCtrlFrame> get controlStream => _ctrlController.stream;

  Future<void> prepare() async {
    await UniversalBle.discoverServices(deviceId);
    try {
      await UniversalBle.requestMtu(deviceId, 512);
    } catch (_) {}
    await UniversalBle.subscribeIndications(deviceId, serviceUuid, ctrlCharUuid);
    _sub?.cancel();
    _sub = UniversalBle.characteristicValueStream(
      deviceId,
      ctrlCharUuid,
      serviceId: serviceUuid,
    ).listen((bytes) {
      try {
        final frame = ImgCtrlFrame.decode(bytes);
        if (!_ctrlController.isClosed) {
          _ctrlController.add(frame);
        }
      } catch (_) {}
    });
  }

  @override
  Future<void> sendControl(Uint8List frameBytes) async {
    await UniversalBle.write(
      deviceId,
      serviceUuid,
      ctrlCharUuid,
      frameBytes,
      withoutResponse: false,
    );
  }

  @override
  Future<void> sendData(Uint8List frameBytes) async {
    await UniversalBle.write(
      deviceId,
      serviceUuid,
      dataCharUuid,
      frameBytes,
      withoutResponse: true,
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _ctrlController.close();
  }
}
