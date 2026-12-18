import 'dart:async';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

class _FaultImageTransport implements ImageTransport {
  final SimulatedImageTransport inner;
  final Duration writeDelay;
  final Duration ackDelay;
  final Duration duplicateAckDelay;
  final bool duplicateAcks;
  final bool legacySeqMismatchOnDuplicate;
  final bool Function(ImgDataFrame frame, int sendCount)? shouldDropData;
  final bool Function(ImgCtrlFrame frame, int ackCount)? shouldDropAck;
  final bool Function(ImgCtrlFrame frame, int count)? shouldDropCtrlResp;
  final bool Function(ImgCtrlFrame frame, int count)? shouldThrowOnCtrlSend;
  final bool Function(ImgDataFrame frame, int sendCount)? shouldThrowOnWrite;
  final bool rejectBeginWhenActive;

  final _ctrl = StreamController<ImgCtrlFrame>.broadcast();
  final _pendingTimers = <Timer>[];
  late final StreamSubscription<ImgCtrlFrame> _sub;
  final sentSeqs = <int>[];
  final sentOffsets = <int>[];
  final sentCtrlOps = <ImgOpcode>[];
  final _seqCounts = <int, int>{};
  final _ctrlSendCounts = <ImgOpcode, int>{};
  final _ctrlRespCounts = <ImgOpcode, int>{};
  int _ackCount = 0;
  int _expectedSeqLegacy = 0;
  int _receivedLegacy = 0;
  bool _activeLegacy = false;
  bool _activeSim = false;
  bool get isActive => _activeSim;

  _FaultImageTransport({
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
    this.shouldThrowOnWrite,
  }) {
    _sub = inner.controlStream.listen(_handleCtrlFromInner);
  }

  void _emitDelayed(ImgCtrlFrame frame, Duration delay) {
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

  void _handleCtrlFromInner(ImgCtrlFrame frame) {
    if (frame.opcode == ImgOpcode.ack) {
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
  Stream<ImgCtrlFrame> get controlStream => _ctrl.stream;

  @override
  Future<void> sendControl(Uint8List frameBytes) async {
    final frame = ImgCtrlFrame.decode(frameBytes);
    sentCtrlOps.add(frame.opcode);
    final sendCount = (_ctrlSendCounts[frame.opcode] ?? 0) + 1;
    _ctrlSendCounts[frame.opcode] = sendCount;
    if (shouldThrowOnCtrlSend?.call(frame, sendCount) ?? false) {
      throw StateError('Simulated BLE control write failure on ${frame.opcode}');
    }
    if (frame.opcode == ImgOpcode.begin) {
      if (rejectBeginWhenActive && _activeSim) {
        _emitDelayed(
          ImgCtrlFrame(ImgOpcode.result, frame.seq,
              Uint8List.fromList([ImgStatus.busy.code])),
          Duration.zero,
        );
        return;
      }
      _activeSim = true;
      _expectedSeqLegacy = 0;
      _receivedLegacy = 0;
      _activeLegacy = true;
    } else if (frame.opcode == ImgOpcode.abort ||
        frame.opcode == ImgOpcode.commit) {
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
    final df = ImgDataFrame.decode(frameBytes);
    final count = (_seqCounts[df.seq] ?? 0) + 1;
    _seqCounts[df.seq] = count;
    sentSeqs.add(df.seq);
    sentOffsets.add(df.offset);

    if (shouldThrowOnWrite?.call(df, count) ?? false) {
      throw StateError('Simulated BLE write failure on seq=${df.seq}');
    }
    if (shouldDropData?.call(df, count) ?? false) {
      return;
    }
    if (legacySeqMismatchOnDuplicate &&
        _activeLegacy &&
        df.seq < _expectedSeqLegacy) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = ImgStatus.seqMismatch.code;
      bd.setUint32(1, _receivedLegacy, Endian.little);
      bd.setUint32(5, _expectedSeqLegacy, Endian.little);
      _handleCtrlFromInner(
          ImgCtrlFrame(ImgOpcode.ack, _expectedSeqLegacy & 0xFFFF, p));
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

  Future<void> injectAck(ImgStatus status, int ackedOffset, int nextSeq) async {
    final p = Uint8List(9);
    final bd = ByteData.sublistView(p);
    p[0] = status.code;
    bd.setUint32(1, ackedOffset, Endian.little);
    bd.setUint32(5, nextSeq, Endian.little);
    _emitDelayed(ImgCtrlFrame(ImgOpcode.ack, nextSeq & 0xFFFF, p), Duration.zero);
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

  test('recovers when the very first data packet (seq=0) is lost', () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final fault = _FaultImageTransport(
      inner: sim,
      shouldDropData: (df, sendCount) => df.seq == 0 && sendCount == 1,
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 200),
      maxRetries: 3,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(2400, (i) => (i * 17 + 3) & 0xff));
    final progress = <int>[];
    var refreshed = false;

    await bleImg.sendFrame(
      encodedBytes: frame,
      onProgress: (sent, total) => progress.add(sent),
      onRefreshing: () => refreshed = true,
    );

    expect(sim.writtenBytes, frame);
    expect(progress.last, frame.length);
    expect(refreshed, isTrue);
    // seq=0 was transmitted twice (initial dropped + retry).
    expect(fault.sentSeqs.where((s) => s == 0).length, 2);
  });

  test('slides 4-packet window cleanly and recovers mid-window packet loss',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    // Drop seq=1, seq=2, seq=3, seq=4, and final partial-window packet once each.
    final dropOnce = <int>{1, 2, 3, 4, 12};
    final fault = _FaultImageTransport(
      inner: sim,
      shouldDropData: (df, sendCount) =>
          sendCount == 1 && dropOnce.contains(df.seq),
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 200),
      maxRetries: 3,
    );
    // 2500 bytes => 13 packets (12 full 200B packets + 1 final 100B packet).
    final frame = Uint8List.fromList(
        List<int>.generate(2500, (i) => (i * 29 + 5) & 0xff));
    final progress = <int>[];

    await bleImg.sendFrame(
      encodedBytes: frame,
      onProgress: (sent, total) {
        if (progress.isNotEmpty) {
          expect(sent, greaterThan(progress.last));
        }
        progress.add(sent);
      },
    );

    expect(sim.writtenBytes, frame);
    expect(progress.last, frame.length);
  });

  test(
      'recovers with 1ms write spacing and 30ms delayed duplicate ACKs/NACKs',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final dropOnce = <int>{0, 5, 11};
    var droppedOkAck = false;
    final fault = _FaultImageTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      ackDelay: const Duration(milliseconds: 30),
      duplicateAcks: true,
      duplicateAckDelay: const Duration(milliseconds: 30),
      shouldDropData: (df, sendCount) =>
          sendCount == 1 && dropOnce.contains(df.seq),
      shouldDropAck: (ctrl, ackCount) {
        if (!droppedOkAck && ctrl.opcode == ImgOpcode.ack) {
          final ack = ImgAck.fromPayload(ctrl.payload);
          if (ack.status == ImgStatus.ok && ack.ackedOffset == 1600) {
            droppedOkAck = true;
            return true;
          }
        }
        return false;
      },
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 250),
      maxRetries: 3,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(3200, (i) => (i * 31 + 11) & 0xff));
    final progress = <int>[];
    var refreshed = false;

    await bleImg.sendFrame(
      encodedBytes: frame,
      onProgress: (sent, total) {
        if (progress.isNotEmpty) {
          expect(sent, greaterThan(progress.last));
        }
        progress.add(sent);
      },
      onRefreshing: () => refreshed = true,
    ).timeout(const Duration(seconds: 10));

    expect(sim.writtenBytes, frame);
    expect(droppedOkAck, isTrue);
    expect(progress.last, frame.length);
    expect(refreshed, isTrue);
  });

  test(
      'recovers against legacy seqMismatch duplicates with 1ms writes and 30ms delayed duplicate ACKs',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    var droppedOkAck = false;
    final fault = _FaultImageTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      ackDelay: const Duration(milliseconds: 30),
      duplicateAcks: true,
      duplicateAckDelay: const Duration(milliseconds: 30),
      legacySeqMismatchOnDuplicate: true,
      shouldDropData: (df, sendCount) =>
          (df.seq == 0 && sendCount == 1) || (df.seq == 6 && sendCount == 1),
      shouldDropAck: (ctrl, ackCount) {
        if (!droppedOkAck && ctrl.opcode == ImgOpcode.ack) {
          final ack = ImgAck.fromPayload(ctrl.payload);
          if (ack.status == ImgStatus.ok && ack.ackedOffset == 2400) {
            droppedOkAck = true;
            return true;
          }
        }
        return false;
      },
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 250),
      maxRetries: 3,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(3200, (i) => (i * 41 + 7) & 0xff));

    await bleImg
        .sendFrame(encodedBytes: frame)
        .timeout(const Duration(seconds: 10));

    expect(sim.writtenBytes, frame);
    expect(droppedOkAck, isTrue);
  });

  test('fails finitely and cleans up session state on persistent packet loss',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    var dropForever = true;
    final fault = _FaultImageTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      ackDelay: const Duration(milliseconds: 30),
      duplicateAcks: true,
      duplicateAckDelay: const Duration(milliseconds: 30),
      shouldDropData: (df, sendCount) => dropForever && df.seq == 0,
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 120),
      maxRetries: 2,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(1600, (i) => (i * 19) & 0xff));

    await expectLater(
      bleImg.sendFrame(encodedBytes: frame).timeout(const Duration(seconds: 5)),
      throwsA(isA<ImageTransferException>()),
    );

    // 1 initial attempt + maxRetries (2) retries => 3 sends of seq=0.
    expect(fault.sentSeqs.where((s) => s == 0).length, 3);
    // Client sent ABORT to release the firmware receiving state.
    expect(fault.sentCtrlOps.last, ImgOpcode.abort);

    // Once loss ends, a new transfer succeeds immediately (not stuck BUSY).
    dropForever = false;
    await bleImg.sendFrame(encodedBytes: frame);
    expect(sim.writtenBytes, frame);
  });

  test('ignores out-of-range ACK payloads and cleans up on write failure',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    var injected = false;
    final fault = _FaultImageTransport(
      inner: sim,
      writeDelay: const Duration(milliseconds: 1),
      shouldDropData: (df, sendCount) => false,
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 200),
      maxRetries: 2,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(1600, (i) => (i * 23) & 0xff));

    await bleImg.sendFrame(
      encodedBytes: frame,
      onProgress: (sent, total) {
        if (!injected && sent == 800) {
          injected = true;
          // Stale earlier ACK and impossible future ACK must both be ignored.
          fault.injectAck(ImgStatus.ok, 400, 2);
          fault.injectAck(ImgStatus.ok, 99999, 500);
        }
      },
    );
    expect(sim.writtenBytes, frame);

    // Mid-window write exception must abort cleanly without leaking timers.
    final sim2 = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final fault2 = _FaultImageTransport(
      inner: sim2,
      shouldThrowOnWrite: (df, sendCount) => df.seq == 2,
    );
    addTearDown(fault2.dispose);
    final bleImg2 = BleImageTransport(
      fault2,
      ackTimeout: const Duration(milliseconds: 150),
      maxRetries: 2,
    );
    await expectLater(
      bleImg2.sendFrame(encodedBytes: frame),
      throwsA(isA<StateError>()),
    );
    expect(fault2.sentCtrlOps.last, ImgOpcode.abort);
  });

  test(
      'BEGIN timeout sends ABORT, preserves TimeoutException, and allows immediate retry',
      () async {
    final sim = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final fault = _FaultImageTransport(
      inner: sim,
      rejectBeginWhenActive: true,
      shouldDropCtrlResp: (frame, count) =>
          frame.opcode == ImgOpcode.info && count == 1,
    );
    addTearDown(fault.dispose);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 2,
    );
    final frame = Uint8List.fromList(
        List<int>.generate(1600, (i) => (i * 13 + 1) & 0xff));

    await expectLater(
      bleImg.sendFrame(encodedBytes: frame),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault.sentCtrlOps, [ImgOpcode.begin, ImgOpcode.abort]);
    expect(fault.isActive, isFalse);

    // Immediate retry must succeed rather than hitting IMG_ERR_BUSY.
    await bleImg.sendFrame(encodedBytes: frame);
    expect(sim.writtenBytes, frame);
    expect(fault.isActive, isFalse);
  });

  test('BEGIN timeout preserves TimeoutException even when ABORT throws or times out',
      () async {
    final frame = Uint8List.fromList(
        List<int>.generate(800, (i) => (i * 7) & 0xff));

    // Case 1: ABORT write itself throws.
    final sim1 = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final fault1 = _FaultImageTransport(
      inner: sim1,
      shouldDropCtrlResp: (f, count) => f.opcode == ImgOpcode.info && count == 1,
      shouldThrowOnCtrlSend: (f, count) => f.opcode == ImgOpcode.abort,
    );
    addTearDown(fault1.dispose);
    final bleImg1 = BleImageTransport(
      fault1,
      ackTimeout: const Duration(milliseconds: 80),
      maxRetries: 1,
    );
    await expectLater(
      bleImg1.sendFrame(encodedBytes: frame),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault1.sentCtrlOps, [ImgOpcode.begin, ImgOpcode.abort]);

    // Case 2: ABORT RESULT times out.
    final sim2 = SimulatedImageTransport(chunkSize: 200, windowSize: 4);
    final fault2 = _FaultImageTransport(
      inner: sim2,
      shouldDropCtrlResp: (f, count) =>
          (f.opcode == ImgOpcode.info && count == 1) ||
          f.opcode == ImgOpcode.result,
    );
    addTearDown(fault2.dispose);
    final bleImg2 = BleImageTransport(
      fault2,
      ackTimeout: const Duration(milliseconds: 80),
      maxRetries: 1,
    );
    await expectLater(
      bleImg2.sendFrame(encodedBytes: frame).timeout(const Duration(seconds: 2)),
      throwsA(isA<TimeoutException>()),
    );
    expect(fault2.sentCtrlOps, [ImgOpcode.begin, ImgOpcode.abort]);
  });

  test('explicit BUSY or badSize rejection on BEGIN does not send ABORT',
      () async {
    final sim = SimulatedImageTransport(
        maxFrameBytes: 30000, chunkSize: 200, windowSize: 4);
    final fault = _FaultImageTransport(
      inner: sim,
      rejectBeginWhenActive: true,
    );
    addTearDown(fault.dispose);

    // Activate an existing session on the receiver.
    await fault.sendControl(
      ImgCtrlFrame(
        ImgOpcode.begin,
        1,
        encodeImgBeginPayload(
          totalSize: 800,
          frameCrc32: 0,
          width: 400,
          height: 300,
        ),
      ).encode(),
    );
    fault.sentCtrlOps.clear();
    expect(fault.isActive, isTrue);

    final bleImg = BleImageTransport(
      fault,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 1,
    );
    await expectLater(
      bleImg.sendFrame(encodedBytes: Uint8List(800)),
      throwsA(predicate<ImageTransferException>(
          (e) => e.status == ImgStatus.busy)),
    );
    expect(fault.sentCtrlOps, [ImgOpcode.begin]);
    expect(fault.isActive, isTrue);

    // Explicit badSize rejection when idle also must not send ABORT.
    final simIdle = SimulatedImageTransport(
        maxFrameBytes: 1000, chunkSize: 200, windowSize: 4);
    final faultIdle = _FaultImageTransport(inner: simIdle);
    addTearDown(faultIdle.dispose);
    final bleIdle = BleImageTransport(
      faultIdle,
      ackTimeout: const Duration(milliseconds: 100),
      maxRetries: 1,
    );
    await expectLater(
      bleIdle.sendFrame(encodedBytes: Uint8List(2000)),
      throwsA(predicate<ImageTransferException>(
          (e) => e.status == ImgStatus.badSize)),
    );
    expect(faultIdle.sentCtrlOps, [ImgOpcode.begin]);
  });
}
