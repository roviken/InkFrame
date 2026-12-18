// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/main.dart';
import 'package:inkframe_studio/ota/real_ble_ota_transport.dart';
import 'package:universal_ble/universal_ble.dart';

void main() {
  final d = BleDevice(
      deviceId: 'ab:cd:ef:01:23:45', name: 'InkFrame-C4-D591BFF7', rssi: -45);
  test('only InkFrame candidates and complete GATT service qualify', () {
    expect(inkFrameCandidate(d), isTrue);
    expect(
        inkFrameCandidate(BleDevice(deviceId: 'x', name: 'Speaker')), isFalse);
    expect(
        inkFrameCandidate(BleDevice(
            deviceId: 'x',
            name: null,
            services: [RealBleOtaTransport.serviceUuid])),
        isTrue);
    expect(advertisedModel(d), 'C4');
    expect(advertisedModel(BleDevice(deviceId: 'x', name: 'InkFrame')), isNull);
    final service = BleService(RealBleOtaTransport.serviceUuid,
        [BleCharacteristic(RealBleOtaTransport.ctrlCharUuid, [], [])]);
    expect(supportsInkFrameOta([service]), isFalse);
    service.characteristics
        .add(BleCharacteristic(RealBleOtaTransport.dataCharUuid, [], []));
    expect(supportsInkFrameOta([service]), isTrue);
  });
  testWidgets('device state drives sidebar, editor, OTA and disconnect',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final state = tester.state(find.byType(Studio)) as dynamic;
    state.update(() {
      state.connectedBleDevice = d;
      state.scannedBleDevices = [d];
    });
    for (final page in [0, 3, 4, 5]) {
      state.update(() => state.page = page);
      await tester.pump();
      expect(find.textContaining(d.name!), findsWidgets);
      expect(find.textContaining(RegExp('演示|模拟|C3A7|v1.0.0')), findsNothing);
      if (page == 4) expect(find.text('未上报'), findsOneWidget);
    }
    state.update(() {
      state.connectedBleDevice = null;
      state.page = 0;
    });
    await tester.pump();
    expect(find.textContaining(d.name!), findsNothing);
    await tester.tap(find.text('连接设备'));
    await tester.pump();
    expect(find.text('开始扫描'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
