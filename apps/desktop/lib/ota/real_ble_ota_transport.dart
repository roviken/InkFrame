import 'dart:async';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:universal_ble/universal_ble.dart';

class RealBleOtaTransport implements OtaTransport {
  static const String serviceUuid = '0100494e-4b46-5241-4d45-000100000000';
  static const String ctrlCharUuid = '0100494e-4b46-5241-4d45-000100000001';
  static const String dataCharUuid = '0100494e-4b46-5241-4d45-000100000002';

  final String deviceId;
  final _ctrlController = StreamController<OtaCtrlFrame>.broadcast();
  StreamSubscription<Uint8List>? _sub;

  RealBleOtaTransport(this.deviceId);

  @override
  Stream<OtaCtrlFrame> get controlStream => _ctrlController.stream;

  Future<void> prepare() async {
    await UniversalBle.discoverServices(deviceId);
    try {
      await UniversalBle.requestMtu(deviceId, 512);
    } catch (_) {
      // Some platforms negotiate MTU automatically
    }
    await UniversalBle.subscribeIndications(deviceId, serviceUuid, ctrlCharUuid);
    _sub?.cancel();
    _sub = UniversalBle.characteristicValueStream(
      deviceId,
      ctrlCharUuid,
      serviceId: serviceUuid,
    ).listen((bytes) {
      try {
        final frame = OtaCtrlFrame.decode(bytes);
        if (!_ctrlController.isClosed) {
          _ctrlController.add(frame);
        }
      } catch (_) {
        // Ignore malformed control frames
      }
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
