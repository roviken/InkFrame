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
  final bool Function(OtaCtrlFrame frame, int count)? shouldDropCtrlResp;
  final bool Function(OtaCtrlFrame frame, int count)? shouldThrowOnCtrlSend;
  final bool rejectBeginWhenActive;

  final _ctrl = StreamController<OtaCtrlFrame>.broadcast();
  final _pendingTimers = <Timer>[];
  late final StreamSubscription<OtaCtrlFrame> _sub;
  final sentSeqs = <int>[];
  final sentCtrlOps = <OtaOpcode>[];
  final _seqCounts = <int, int>{};
  final _ctrlSendCounts = <OtaOpcode, int>{};
  final _ctrlRespCounts = <OtaOpcode, int>{};
  int _ackCount = 0;
  int _expectedSeqLegacy = 0;
  int _receivedLegacy = 0;
  bool _activeLegacy = false;
  bool _activeSim = false;
  bool get isActive => _activeSim;

  _FaultOtaTransport({
    required this.inner,
    this.writeDelay = Duration.zero,
    this.ackDelay = Duration.zero,
    this.duplicateAckDelay = Duration.zero,
    this.duplicateAcks = false,
    this.legacySeqMismatchOnDuplicate = false,
    this.rejectBeginWhenActive = false,
    this.shouldDropData,
    this.shouldDropAck,
    this.shouldDropCtrlResp,
    this.shouldThrowOnCtrlSend,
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
    final respCount = (_ctrlRespCounts[frame.opcode] ?? 0) + 1;
    _ctrlRespCounts[frame.opcode] = respCount;
    if (shouldDropCtrlResp?.call(frame, respCount) ?? false) {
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
    final sendCount = (_ctrlSendCounts[frame.opcode] ?? 0) + 1;
    _ctrlSendCounts[frame.opcode] = sendCount;
    if (shouldThrowOnCtrlSend?.call(frame, sendCount) ?? false) {
      throw StateError('Simulated BLE OTA control write failure on ${frame.opcode}');
    }
    if (frame.opcode == OtaOpcode.begin) {
      if (rejectBeginWhenActive && _activeSim) {
        _emitDelayed(
          OtaCtrlFrame(OtaOpcode.result, frame.seq,
              Uint8List.fromList([OtaStatus.busy.code])),
          Duration.zero,
        );
        return;
      }
      _activeSim = true;
      _expectedSeqLegacy = 0;
      _receivedLegacy = 0;
      _activeLegacy = true;
    } else if (frame.opcode == OtaOpcode.abort ||
        frame.opcode == OtaOpcode.commit) {
      _activeSim = false;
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

  test(
      'OTA BEGIN timeout sends ABORT, preserves TimeoutException, and allows immediate retry',
      () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    final fault = _FaultOtaTransport(
      inner: sim,
      rejectBeginWhenActive: true,
      shouldDropCtrlResp: (frame, count) =>
          frame.opcode == OtaOpcode.info && count == 1,
    );
    addTearDown(fault.dispose);

    final ble = BleOtaTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 2,
    );
    final fw = Uint8List.fromList(
        List<int>.generate(960, (i) => (i * 15 + 2) & 0xff));

    await expectLater(
      ble.begin(
        sessionId: 101,
        totalSize: fw.length,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault.sentCtrlOps, [OtaOpcode.begin, OtaOpcode.abort]);
    expect(fault.isActive, isFalse);

    // Immediate retry must succeed rather than hitting OTA_ERR_BUSY.
    final session = await ble.begin(
      sessionId: 102,
      totalSize: fw.length,
      sha256Bytes: Uint8List(32),
      model: 'C4',
      signatureBytes: Uint8List.fromList([1, 2, 3]),
    );
    await ble.transferFirmware(firmwareBytes: fw, session: session);
    await ble.verifyAndCommit();
    expect(sim.writtenBytes, fw);
  });

  test(
      'OTA BEGIN timeout preserves TimeoutException even when ABORT throws or times out',
      () async {
    // Case 1: ABORT write itself throws.
    final sim1 = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    final fault1 = _FaultOtaTransport(
      inner: sim1,
      shouldDropCtrlResp: (f, count) => f.opcode == OtaOpcode.info && count == 1,
      shouldThrowOnCtrlSend: (f, count) => f.opcode == OtaOpcode.abort,
    );
    addTearDown(fault1.dispose);
    final ble1 = BleOtaTransport(
      fault1,
      ackTimeout: const Duration(milliseconds: 80),
      maxRetries: 1,
    );
    await expectLater(
      ble1.begin(
        sessionId: 103,
        totalSize: 960,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault1.sentCtrlOps, [OtaOpcode.begin, OtaOpcode.abort]);

    // Case 2: ABORT RESULT times out.
    final sim2 = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    final fault2 = _FaultOtaTransport(
      inner: sim2,
      shouldDropCtrlResp: (f, count) =>
          (f.opcode == OtaOpcode.info && count == 1) ||
          f.opcode == OtaOpcode.result,
    );
    addTearDown(fault2.dispose);
    final ble2 = BleOtaTransport(
      fault2,
      ackTimeout: const Duration(milliseconds: 80),
      maxRetries: 1,
    );
    await expectLater(
      ble2
          .begin(
            sessionId: 104,
            totalSize: 960,
            sha256Bytes: Uint8List(32),
            model: 'C4',
            signatureBytes: Uint8List.fromList([1, 2, 3]),
          )
          .timeout(const Duration(seconds: 2)),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault2.sentCtrlOps, [OtaOpcode.begin, OtaOpcode.abort]);
  });

  test('OTA explicit BUSY or model rejection on BEGIN does not send ABORT',
      () async {
    final sim = SimulatedOtaTransport(
        deviceModel: 'C4', chunkSize: 240, windowSize: 4);
    final fault = _FaultOtaTransport(
      inner: sim,
      rejectBeginWhenActive: true,
    );
    addTearDown(fault.dispose);

    // Start an existing active session.
    await fault.sendControl(
      OtaCtrlFrame(
        OtaOpcode.begin,
        1,
        encodeOtaBeginPayload(
          sessionId: 201,
          totalSize: 960,
          sha256Bytes: Uint8List(32),
          model: 'C4',
          signatureBytes: Uint8List.fromList([1]),
        ),
      ).encode(),
    );
    fault.sentCtrlOps.clear();
    expect(fault.isActive, isTrue);

    final ble = BleOtaTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 1,
    );
    await expectLater(
      ble.begin(
        sessionId: 202,
        totalSize: 960,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1]),
      ),
      throwsA(predicate<OtaTransferException>(
          (e) => e.status == OtaStatus.busy)),
    );
    expect(fault.sentCtrlOps, [OtaOpcode.begin]);
    expect(fault.isActive, isTrue);

    // Model rejection when idle also must not send ABORT.
    final simIdle = SimulatedOtaTransport(
        deviceModel: 'C3', chunkSize: 240, windowSize: 4);
    final faultIdle = _FaultOtaTransport(inner: simIdle);
    addTearDown(faultIdle.dispose);
    final bleIdle = BleOtaTransport(
      faultIdle,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 1,
    );
    await expectLater(
      bleIdle.begin(
        sessionId: 203,
        totalSize: 960,
        sha256Bytes: Uint8List(32),
        model: 'C4',
        signatureBytes: Uint8List.fromList([1]),
      ),
      throwsA(predicate<OtaTransferException>(
          (e) => e.status == OtaStatus.modelIncompatible)),
    );
    expect(faultIdle.sentCtrlOps, [OtaOpcode.begin]);
  });
}
