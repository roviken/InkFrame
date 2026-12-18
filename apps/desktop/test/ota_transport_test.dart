import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encodes and decodes control and data frames with CRC32 check', () {
    final ctrl = OtaCtrlFrame(
        OtaOpcode.begin, 42, Uint8List.fromList([1, 2, 3, 4]));
    final encodedCtrl = ctrl.encode();
    final decodedCtrl = OtaCtrlFrame.decode(encodedCtrl);
    expect(decodedCtrl.opcode, OtaOpcode.begin);
    expect(decodedCtrl.seq, 42);
    expect(decodedCtrl.payload, [1, 2, 3, 4]);

    encodedCtrl[7] ^= 0xFF;
    expect(() => OtaCtrlFrame.decode(encodedCtrl), throwsFormatException);

    final df = OtaDataFrame(
        5, 1200, Uint8List.fromList(List.generate(32, (i) => i)));
    final encodedData = df.encode();
    final decodedData = OtaDataFrame.decode(encodedData);
    expect(decodedData.seq, 5);
    expect(decodedData.offset, 1200);
    expect(decodedData.data.length, 32);

    encodedData[12] ^= 0x01;
    expect(() => OtaDataFrame.decode(encodedData), throwsFormatException);
  });

  test('transfers firmware through SimulatedOtaTransport with window ACKs',
      () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 128, windowSize: 3);
    final ble = BleOtaTransport(sim);
    final fw = Uint8List.fromList(List.generate(1000, (i) => (i * 7) & 0xff));
    final sha = Uint8List(32);
    final sig = Uint8List.fromList([1, 2, 3, 4]);

    final session = await ble.begin(
      sessionId: 1001,
      totalSize: fw.length,
      sha256Bytes: sha,
      model: 'C4',
      signatureBytes: sig,
    );

    final progressOffsets = <int>[];
    await ble.transferFirmware(
      firmwareBytes: fw,
      session: session,
      onProgress: (sent, total) => progressOffsets.add(sent),
    );
    await ble.verifyAndCommit();

    expect(sim.writtenBytes, fw);
    expect(progressOffsets.last, fw.length);
  });

  test('supports pause and resume from exact checkpoint', () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 100, windowSize: 2);
    final ble = BleOtaTransport(sim);
    final fw = Uint8List.fromList(List.generate(950, (i) => i & 0xff));

    final s1 = await ble.begin(
      sessionId: 2026,
      totalSize: fw.length,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([9, 8, 7]),
    );

    await ble.transferFirmware(
      firmwareBytes: fw,
      session: s1,
      onProgress: (sent, total) {
        if (sent >= 400) ble.requestPause();
      },
    );

    expect(sim.writtenBytes.length, greaterThanOrEqualTo(400));
    expect(sim.writtenBytes.length, lessThan(fw.length));

    final s2 = await ble.resume(2026);
    expect(s2.receivedBytes, sim.writtenBytes.length);

    await ble.transferFirmware(firmwareBytes: fw, session: s2);
    await ble.verifyAndCommit();
    expect(sim.writtenBytes, fw);
  });

  test('rejects incompatible model, insufficient space, and invalid signature',
      () async {
    final simWrongModel = SimulatedOtaTransport(deviceModel: 'C3');
    final ble1 = BleOtaTransport(simWrongModel);
    await expectLater(
      ble1.begin(
        sessionId: 1,
        totalSize: 512,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1]),
      ),
      throwsA(predicate<OtaTransferException>(
          (e) => e.status == OtaStatus.modelIncompatible)),
    );

    final simSmall = SimulatedOtaTransport(maxSlotBytes: 256);
    final ble2 = BleOtaTransport(simSmall);
    await expectLater(
      ble2.begin(
        sessionId: 2,
        totalSize: 512,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1]),
      ),
      throwsA(
          predicate<OtaTransferException>((e) => e.status == OtaStatus.noSpace)),
    );

    final simBadSig = SimulatedOtaTransport(rejectSignature: true);
    final ble3 = BleOtaTransport(simBadSig);
    final s3 = await ble3.begin(
      sessionId: 3,
      totalSize: 128,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([1]),
    );
    await ble3.transferFirmware(firmwareBytes: Uint8List(128), session: s3);
    await expectLater(
      ble3.verifyAndCommit(),
      throwsA(predicate<OtaTransferException>(
          (e) => e.status == OtaStatus.signatureInvalid)),
    );
  });
}
