import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

void main() {
  test('encodes 400x300 4-color RGBA to 30,000-byte JD79668 MSB format', () {
    final rgba = Uint8List(400 * 300 * 4);
    // Fill every pixel with white (0xfa, 0xf7, 0xe8, 0xff) -> code 1 -> 0x55
    for (var i = 0; i < 400 * 300; i++) {
      rgba[i * 4] = 0xfa;
      rgba[i * 4 + 1] = 0xf7;
      rgba[i * 4 + 2] = 0xe8;
      rgba[i * 4 + 3] = 0xff;
    }
    final whiteFrame = encodeJd79668Bwry(rgba);
    expect(whiteFrame.length, 30000);
    expect(whiteFrame.every((b) => b == 0x55), isTrue);

    // First 4 pixels: Black(0), White(1), Yellow(2), Red(3) -> 0x1B
    final bwyr = [
      (0x17, 0x17, 0x17),
      (0xfa, 0xf7, 0xe8),
      (0xf2, 0xc7, 0x2b),
      (0xde, 0x38, 0x32),
    ];
    for (var p = 0; p < 4; p++) {
      rgba[p * 4] = bwyr[p].$1;
      rgba[p * 4 + 1] = bwyr[p].$2;
      rgba[p * 4 + 2] = bwyr[p].$3;
    }
    final patternFrame = encodeJd79668Bwry(rgba);
    expect(patternFrame[0], 0x1B);
  });

  test('transfers 30,000-byte image frame through SimulatedImageTransport',
      () async {
    final sim = SimulatedImageTransport();
    final bleImg = BleImageTransport(sim);
    final frame = Uint8List.fromList(
        List<int>.generate(30000, (i) => (i * 13) & 0xff));

    final progress = <int>[];
    var refreshed = false;
    await bleImg.sendFrame(
      encodedBytes: frame,
      onProgress: (sent, total) => progress.add(sent),
      onRefreshing: () => refreshed = true,
    );

    expect(sim.writtenBytes, frame);
    expect(progress.last, 30000);
    expect(refreshed, isTrue);
  });

  test('supports cancelling image transfer mid-flight', () async {
    final sim = SimulatedImageTransport();
    final bleImg = BleImageTransport(sim);
    final frame = Uint8List(30000);

    await expectLater(
      bleImg.sendFrame(
        encodedBytes: frame,
        onProgress: (sent, total) {
          if (sent >= 4000) bleImg.requestAbort();
        },
      ),
      throwsA(isA<ImageTransferException>()),
    );
  });
}
