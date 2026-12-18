import 'dart:async';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

class _FaultOtaTransport implements OtaTransport {
  final SimulatedOtaTransport inner;
  final Duration writeDelay;
  final Duration ackDelay;
  final Duration duplicateAckDelay;
  final bool duplicateAcks;
  final bool legacySeqMismatchOnDuplicate;
  final bool Function(OtaDataFrame frame, int sendCount)? shouldDropData;
  final bool Function(OtaCtrlFrame frame, int ackCount)? shouldDropAck;

  final _ctrl = StreamController<OtaCtrlFrame>.broadcast();
  final _pendingTimers = <Timer>[];
  late final StreamSubscription<OtaCtrlFrame> _sub;
  final sentSeqs = <int>[];
  final sentCtrlOps = <OtaOpcode>[];
  final _seqCounts = <int, int>{};
  int _ackCount = 0;
  int _expectedSeqLegacy = 0;
  int _receivedLegacy = 0;
  bool _activeLegacy = false;

  _FaultOtaTransport({
    required this.inner,
    this.writeDelay = Duration.zero,
    this.ackDelay = Duration.zero,
    this.duplicateAckDelay = Duration.zero,
    this.duplicateAcks = false,
    this.legacySeqMismatchOnDuplicate = false,
    this.shouldDropData,
    this.shouldDropAck,
  }) {
    _sub = inner.controlStream.listen(_handleCtrlFromInner);
  }

  void _emitDelayed(OtaCtrlFrame frame, Duration delay) {
    if (delay == Duration.zero) {
      scheduleMicrotask(() {
        if (!_ctrl.isClosed) _ctrl.add(frame);
      });
      return;
    }
    late final Timer t;
    t = Timer(delay, () {
      _pendingTimers.remove(t);
      if (!_ctrl.isClosed) _ctrl.add(frame);
    });
    _pendingTimers.add(t);
  }

  void _handleCtrlFromInner(OtaCtrlFrame frame) {
    if (frame.opcode == OtaOpcode.ack) {
      _ackCount += 1;
      if (shouldDropAck?.call(frame, _ackCount) ?? false) {
        return;
      }
      _emitDelayed(frame, ackDelay);
      if (duplicateAcks) {
        _emitDelayed(frame, ackDelay + duplicateAckDelay);
      }
      return;
    }
    _emitDelayed(frame, Duration.zero);
  }

  @override
  Stream<OtaCtrlFrame> get controlStream => _ctrl.stream;

  @override
  Future<void> sendControl(Uint8List frameBytes) async {
    final frame = OtaCtrlFrame.decode(frameBytes);
    sentCtrlOps.add(frame.opcode);
    if (frame.opcode == OtaOpcode.begin) {
      _expectedSeqLegacy = 0;
      _receivedLegacy = 0;
      _activeLegacy = true;
    } else if (frame.opcode == OtaOpcode.abort ||
        frame.opcode == OtaOpcode.commit) {
      _activeLegacy = false;
    }
    await inner.sendControl(frameBytes);
  }

  @override
  Future<void> sendData(Uint8List frameBytes) async {
    if (writeDelay > Duration.zero) {
      await Future.delayed(writeDelay);
    }
    final df = OtaDataFrame.decode(frameBytes);
    final count = (_seqCounts[df.seq] ?? 0) + 1;
    _seqCounts[df.seq] = count;
    sentSeqs.add(df.seq);

    if (shouldDropData?.call(df, count) ?? false) {
      return;
    }
    if (legacySeqMismatchOnDuplicate &&
        _activeLegacy &&
        df.seq < _expectedSeqLegacy) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = OtaStatus.seqMismatch.code;
      bd.setUint32(1, _receivedLegacy, Endian.little);
      bd.setUint32(5, _expectedSeqLegacy, Endian.little);
      _handleCtrlFromInner(
          OtaCtrlFrame(OtaOpcode.ack, _expectedSeqLegacy & 0xFFFF, p));
      return;
    }
    if (legacySeqMismatchOnDuplicate &&
        _activeLegacy &&
        df.seq == _expectedSeqLegacy &&
        df.offset == _receivedLegacy) {
      _receivedLegacy += df.data.length;
      _expectedSeqLegacy += 1;
    }
    await inner.sendData(frameBytes);
  }

  Future<void> dispose() async {
    for (final t in _pendingTimers) {
      t.cancel();
    }
    _pendingTimers.clear();
    await _sub.cancel();
    await _ctrl.close();
  }
}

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

  test('recovers first-packet loss, 4-packet window loss, and delayed dup ACKs',
      () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    final dropOnce = <int>{0, 1, 5, 11};
    var droppedOkAck = false;
    final fault = _FaultOtaTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      ackDelay: const Duration(milliseconds: 30),
      duplicateAcks: true,
      duplicateAckDelay: const Duration(milliseconds: 30),
      legacySeqMismatchOnDuplicate: true,
      shouldDropData: (df, sendCount) =>
          sendCount == 1 && dropOnce.contains(df.seq),
      shouldDropAck: (ctrl, ackCount) {
        if (!droppedOkAck && ctrl.opcode == OtaOpcode.ack) {
          final ack = OtaAck.fromPayload(ctrl.payload);
          if (ack.status == OtaStatus.ok && ack.ackedOffset == 1920) {
            droppedOkAck = true;
            return true;
          }
        }
        return false;
      },
    );
    addTearDown(fault.dispose);

    final ble = BleOtaTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 250),
      maxRetries: 3,
    );
    final fw = Uint8List.fromList(
        List<int>.generate(3000, (i) => (i * 37 + 9) & 0xff));

    final session = await ble.begin(
      sessionId: 77,
      totalSize: fw.length,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([1, 2, 3, 4]),
    );

    final progress = <int>[];
    await ble.transferFirmware(
      firmwareBytes: fw,
      session: session,
      onProgress: (sent, total) {
        if (progress.isNotEmpty) {
          expect(sent, greaterThan(progress.last));
        }
        progress.add(sent);
      },
    ).timeout(const Duration(seconds: 10));
    await ble.verifyAndCommit();

    expect(sim.writtenBytes, fw);
    expect(droppedOkAck, isTrue);
    expect(progress.last, fw.length);
  });

  test('fails finitely and cleans up OTA session on persistent packet loss',
      () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    var dropForever = true;
    final fault = _FaultOtaTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      ackDelay: const Duration(milliseconds: 30),
      duplicateAcks: true,
      duplicateAckDelay: const Duration(milliseconds: 30),
      shouldDropData: (df, sendCount) => dropForever && df.seq == 0,
    );
    addTearDown(fault.dispose);

    final ble = BleOtaTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 120),
      maxRetries: 2,
    );
    final fw = Uint8List.fromList(
        List<int>.generate(1920, (i) => (i * 11) & 0xff));

    final s1 = await ble.begin(
      sessionId: 88,
      totalSize: fw.length,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([1, 2, 3]),
    );

    await expectLater(
      ble
          .transferFirmware(firmwareBytes: fw, session: s1)
          .timeout(const Duration(seconds: 5)),
      throwsA(isA<OtaTransferException>()),
    );

    expect(fault.sentSeqs.where((s) => s == 0).length, 3);
    expect(fault.sentCtrlOps.last, OtaOpcode.abort);

    // Next OTA session succeeds immediately once loss stops.
    dropForever = false;
    final s2 = await ble.begin(
      sessionId: 89,
      totalSize: fw.length,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([1, 2, 3]),
    );
    await ble.transferFirmware(firmwareBytes: fw, session: s2);
    await ble.verifyAndCommit();
    expect(sim.writtenBytes, fw);
  });
}
