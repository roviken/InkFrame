// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/main.dart';
import 'package:inkframe_mobile/screens/device_ota_screen.dart';
import 'package:universal_ble/universal_ble.dart';

BleDevice _device({
  required String id,
  String? name,
  List<String> services = const [],
  int rssi = -50,
}) =>
    BleDevice(deviceId: id, name: name, services: services, rssi: rssi);

BleService _completeService(
        String serviceUuid, String ctrlUuid, String dataUuid) =>
    BleService(serviceUuid, [
      BleCharacteristic(ctrlUuid, const [], const []),
      BleCharacteristic(dataUuid, const [], const []),
    ]);

void main() {
  const ota = MobileBleTransport.otaServiceUuid;
  const img = MobileBleTransport.imgServiceUuid;

  group('InkFrame scan candidates', () {
    test('accepts advertised exclusive OTA or image service UUID', () {
      expect(
        isInkFrameBleDevice(_device(id: 'ota', name: null, services: [ota])),
        isTrue,
      );
      expect(
        isInkFrameBleDevice(_device(id: 'img', name: '', services: [img])),
        isTrue,
      );
    });

    test('accepts old firmware that only advertises the InkFrame name prefix',
        () {
      expect(
        isInkFrameBleDevice(_device(id: 'old', name: 'InkFrame-C4-A1B2C3D4')),
        isTrue,
      );
      expect(
          isInkFrameBleDevice(_device(id: 'bare', name: 'InkFrame')), isTrue);
      expect(
        isInkFrameBleDevice(_device(id: 'under', name: 'inkframe_legacy')),
        isTrue,
      );
    });

    test('rejects similar names that are not InkFrame boundary matches', () {
      for (final name in [
        'InkFrameX',
        'InkFramer',
        'InkFramePro',
        'MyInkFrame',
        'NotInkFrame',
        'Ink Frame',
      ]) {
        expect(
          isInkFrameBleDevice(_device(id: name, name: name)),
          isFalse,
          reason: name,
        );
      }
    });

    test('excludes headphones and other named non-e-paper devices', () {
      for (final name in [
        'AirPods Pro',
        'WH-1000XM5',
        'Galaxy Buds',
        'Speaker',
        'Pixel Watch',
      ]) {
        expect(
          isInkFrameBleDevice(_device(id: name, name: name)),
          isFalse,
          reason: name,
        );
      }
    });

    test('rejects unnamed devices without the exclusive service', () {
      expect(isInkFrameBleDevice(_device(id: 'anon', name: null)), isFalse);
      expect(isInkFrameBleDevice(_device(id: 'empty', name: '')), isFalse);
    });
  });

  group('scan list ingestion', () {
    test('keeps only InkFrame candidates and count matches the visible list',
        () {
      final ctrl = MobileStudioController(persistent: false);
      addTearDown(ctrl.dispose);

      final advertisements = [
        _device(id: 'hp', name: 'AirPods Pro', rssi: -20),
        _device(id: 'old', name: 'InkFrame-C4-A1B2C3D4', rssi: -40),
        _device(id: 'anon-svc', name: null, services: [ota], rssi: -35),
        _device(id: 'speaker', name: 'Speaker', rssi: -30),
        _device(id: 'similar', name: 'InkFrameX', rssi: -25),
        _device(id: 'img-only', name: '', services: [img], rssi: -45),
        _device(id: 'anon', name: null, rssi: -15),
      ];

      for (final d in advertisements) {
        ctrl.considerScannedDevice(d);
      }

      expect(ctrl.scannedDevices.map((d) => d.deviceId), [
        'anon-svc',
        'old',
        'img-only',
      ]);
      expect(ctrl.scannedDevices.length, 3);
      expect(ctrl.scannedDevices.every(isInkFrameBleDevice), isTrue);
    });

    test('does not rely on a system withServices scan filter', () {
      expect(mobileBleScanUsesSystemServiceFilter, isFalse);
      expect(
        isInkFrameBleDevice(_device(id: 'old', name: 'InkFrame')),
        isTrue,
      );
    });
  });

  group('GATT identity after connect', () {
    test('name alone is not enough to confirm InkFrame identity', () {
      expect(supportsInkFrameGatt(const []), isFalse);
      expect(
        supportsInkFrameGatt([
          BleService('180a', [
            BleCharacteristic('2a26', const [], const []),
          ]),
        ]),
        isFalse,
      );
    });

    test('requires complete OTA or image GATT service with control and data',
        () {
      expect(
        supportsInkFrameGatt([
          BleService(ota, [
            BleCharacteristic(
                MobileBleTransport.otaCtrlUuid, const [], const []),
          ]),
        ]),
        isFalse,
      );
      expect(
        supportsInkFrameGatt([
          _completeService(
            ota,
            MobileBleTransport.otaCtrlUuid,
            MobileBleTransport.otaDataUuid,
          ),
        ]),
        isTrue,
      );
      expect(
        supportsInkFrameGatt([
          _completeService(
            img,
            MobileBleTransport.imgCtrlUuid,
            MobileBleTransport.imgDataUuid,
          ),
        ]),
        isTrue,
      );
    });
  });

  testWidgets('device list count matches displayed InkFrame rows',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final ctrl = MobileStudioController(persistent: false);
    ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
    addTearDown(ctrl.dispose);
    ctrl.considerScannedDevice(_device(id: 'hp', name: 'AirPods Pro'));
    ctrl.considerScannedDevice(
      _device(id: 'ink', name: 'InkFrame-C4-A1B2C3D4'),
    );
    ctrl.considerScannedDevice(
      _device(id: 'svc', name: null, services: [ota]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeviceScreen(
            ctrl: ctrl,
            onOpenOta: () {},
            onToast: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('发现 2 台 BLE 设备'), findsOneWidget);
    expect(find.text('InkFrame-C4-A1B2C3D4'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('AirPods Pro'), findsNothing);
    expect(find.text('连接'), findsNWidgets(2));
  });

  testWidgets('navigating to Device still works with the filtered list',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.tap(find.text('设备').last);
    await tester.pumpAndSettle();
    expect(find.text('管理你的墨水屏设备'), findsOneWidget);
  });
}
