import 'dart:typed_data';
import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

class _Receiver extends SimulatedImageTransport {
  final ops = <ImgOpcode>[];
  @override
  Future<void> sendControl(Uint8List bytes) {
    ops.add(ImgCtrlFrame.decode(bytes).opcode);
    return super.sendControl(bytes);
  }
}

void main() {
  test('C3 two-plane frame, MSB first, BLE round trip', () async {
    final pixels = Uint8List(400 * 300 * 4)..fillRange(0, 400 * 300 * 4, 255);
    pixels.fillRange(0, 3, 0);
    pixels[9] = pixels[10] = 0;
    pixels.fillRange(400 * 4, 400 * 4 + 3, 0);
    pixels[pixels.length - 3] = pixels[pixels.length - 2] = 0;
    final bytes = encodePanelFrame(DisplayProfile.c3, pixels);
    expect(bytes.length, 30000);
    expect(bytes[0], 0x7f);
    expect(bytes[50], 0x7f);
    expect(bytes[15000], 0x20);
    expect(bytes.last, 1);
    final receiver = _Receiver();
    await BleImageTransport(receiver)
        .sendFrame(encodedBytes: bytes, bwrPlanes: true);
    expect(receiver.ops.first.code, 0x18);
    expect(receiver.writtenBytes, orderedEquals(bytes));
    expect(ImgOpcode.begin.code, 0x11);
  });
  test('C3 rejects bad lengths, unaligned rows and yellow', () {
    expect(() => encodeSsd1683Bwr(Uint8List(1)), throwsArgumentError);
    expect(() => encodeSsd1683Bwr(Uint8List(28), width: 7, height: 1),
        throwsArgumentError);
    final p = Uint8List(32)
      ..[0] = 255
      ..[1] = 255;
    expect(() => encodeSsd1683Bwr(p, width: 8, height: 1), throwsArgumentError);
  });
}
