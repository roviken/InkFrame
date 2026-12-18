import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'ota_frames.dart';

abstract interface class OtaTransport {
  Stream<OtaCtrlFrame> get controlStream;
  Future<void> sendControl(Uint8List frameBytes);
  Future<void> sendData(Uint8List frameBytes);
}

class OtaTransferException implements Exception {
  final String message;
  final OtaStatus? status;
  const OtaTransferException(this.message, [this.status]);
  @override
  String toString() => 'OtaTransferException($status): $message';
}

class BleOtaTransport {
  final OtaTransport transport;
  final Duration ackTimeout;
  final int maxRetries;

  bool _paused = false;
  bool _aborted = false;

  BleOtaTransport(
    this.transport, {
    this.ackTimeout = const Duration(seconds: 3),
    this.maxRetries = 3,
  });

  void requestPause() => _paused = true;
  void requestAbort() => _aborted = true;

  Future<OtaCtrlFrame> _waitResponse(
      bool Function(OtaCtrlFrame) predicate) async {
    return transport.controlStream
        .firstWhere(predicate)
        .timeout(ackTimeout);
  }

  Future<OtaSessionInfo> begin({
    required int sessionId,
    required int totalSize,
    required Uint8List sha256Bytes,
    required String model,
    required Uint8List signatureBytes,
  }) async {
    _paused = false;
    _aborted = false;
    final payload = encodeOtaBeginPayload(
      sessionId: sessionId,
      totalSize: totalSize,
      sha256Bytes: sha256Bytes,
      model: model,
      signatureBytes: signatureBytes,
    );
    final future = _waitResponse((f) =>
        f.opcode == OtaOpcode.info || f.opcode == OtaOpcode.result);
    await transport.sendControl(
        OtaCtrlFrame(OtaOpcode.begin, 1, payload).encode());
    final resp = await future;
    if (resp.opcode == OtaOpcode.result) {
      final status = OtaStatus.fromCode(resp.payload[0]);
      throw OtaTransferException('Device rejected OTA_BEGIN', status);
    }
    return OtaSessionInfo.fromPayload(resp.payload);
  }

  Future<OtaSessionInfo> resume(int sessionId) async {
    _paused = false;
    final p = Uint8List(4);
    ByteData.sublistView(p).setUint32(0, sessionId, Endian.little);
    final future = _waitResponse((f) =>
        f.opcode == OtaOpcode.info || f.opcode == OtaOpcode.result);
    await transport.sendControl(OtaCtrlFrame(OtaOpcode.resume, 1, p).encode());
    final resp = await future;
    if (resp.opcode == OtaOpcode.result) {
      final status = OtaStatus.fromCode(resp.payload[0]);
      throw OtaTransferException('Device rejected OTA_RESUME', status);
    }
    return OtaSessionInfo.fromPayload(resp.payload);
  }

  Future<void> abort() async {
    _aborted = true;
    final future = _waitResponse((f) => f.opcode == OtaOpcode.result);
    await transport.sendControl(
        OtaCtrlFrame(OtaOpcode.abort, 1, Uint8List(0)).encode());
    await future;
  }

  Future<void> transferFirmware({
    required Uint8List firmwareBytes,
    required OtaSessionInfo session,
    void Function(int sentBytes, int totalBytes)? onProgress,
  }) async {
    var offset = session.receivedBytes;
    var seq = session.nextSeq;
    final total = firmwareBytes.length;
    final chunkSize = session.chunkSize;
    final windowSize = session.windowSize < 1 ? 1 : session.windowSize;

    while (offset < total) {
      if (_aborted) {
        await abort();
        throw const OtaTransferException('OTA aborted by user', OtaStatus.ok);
      }
      if (_paused) {
        final pauseAck = _waitResponse((f) => f.opcode == OtaOpcode.ack);
        await transport.sendControl(
            OtaCtrlFrame(OtaOpcode.pause, seq & 0xFFFF, Uint8List(0)).encode());
        await pauseAck;
        return;
      }

      var attempt = 0;
      while (true) {
        final windowStartOffset = offset;
        final windowStartSeq = seq;
        var sentInWindow = 0;
        var curOffset = windowStartOffset;
        var curSeq = windowStartSeq;

        final ackFuture = _waitResponse(
            (f) => f.opcode == OtaOpcode.ack || f.opcode == OtaOpcode.result);

        while (sentInWindow < windowSize && curOffset < total) {
          final end =
              (curOffset + chunkSize > total) ? total : curOffset + chunkSize;
          final chunk = firmwareBytes.sublist(curOffset, end);
          await transport.sendData(OtaDataFrame(curSeq, curOffset, chunk).encode());
          curOffset = end;
          curSeq += 1;
          sentInWindow += 1;
        }

        try {
          final resp = await ackFuture;
          if (resp.opcode == OtaOpcode.result) {
            final st = OtaStatus.fromCode(resp.payload[0]);
            throw OtaTransferException('Device aborted transfer', st);
          }
          final ack = OtaAck.fromPayload(resp.payload);
          if (ack.status == OtaStatus.ok && ack.ackedOffset == curOffset) {
            offset = ack.ackedOffset;
            seq = ack.nextSeq;
            onProgress?.call(offset, total);
            break;
          }
          attempt += 1;
          if (attempt > maxRetries) {
            throw OtaTransferException(
                'Transfer failed after $maxRetries retries', ack.status);
          }
          offset = ack.ackedOffset;
          seq = ack.nextSeq;
        } on TimeoutException {
          attempt += 1;
          if (attempt > maxRetries) {
            throw const OtaTransferException('ACK timeout exceeded');
          }
        }
      }
    }
  }

  Future<void> verifyAndCommit() async {
    final verFuture = _waitResponse((f) => f.opcode == OtaOpcode.result);
    await transport.sendControl(
        OtaCtrlFrame(OtaOpcode.verify, 1, Uint8List(0)).encode());
    final verResp = await verFuture;
    final verStatus = OtaStatus.fromCode(verResp.payload[0]);
    if (verStatus != OtaStatus.ok) {
      throw OtaTransferException('Device verification failed', verStatus);
    }

    final comFuture = _waitResponse((f) => f.opcode == OtaOpcode.result);
    await transport.sendControl(
        OtaCtrlFrame(OtaOpcode.commit, 2, Uint8List(0)).encode());
    final comResp = await comFuture;
    final comStatus = OtaStatus.fromCode(comResp.payload[0]);
    if (comStatus != OtaStatus.ok) {
      throw OtaTransferException('Device commit failed', comStatus);
    }
  }
}

/// In-memory simulated ESP32-C3 OTA target for desktop demo and tests.
class SimulatedOtaTransport implements OtaTransport {
  final String deviceModel;
  final int maxSlotBytes;
  final int chunkSize;
  final int windowSize;
  final bool rejectSignature;

  final _ctrlController = StreamController<OtaCtrlFrame>.broadcast();
  final _buffer = <int>[];

  int _sessionId = 0;
  int _totalSize = 0;
  int _expectedSeq = 0;
  int _windowCount = 0;
  bool _active = false;
  bool _paused = false;
  bool _verified = false;
  Uint8List? _expectedSha256;

  SimulatedOtaTransport({
    this.deviceModel = 'C4',
    this.maxSlotBytes = 1728 * 1024,
    this.chunkSize = 240,
    this.windowSize = 4,
    this.rejectSignature = false,
  });

  @override
  Stream<OtaCtrlFrame> get controlStream => _ctrlController.stream;

  void _emitCtrl(OtaOpcode op, int seq, Uint8List payload) {
    scheduleMicrotask(() {
      if (!_ctrlController.isClosed) {
        _ctrlController.add(OtaCtrlFrame(op, seq, payload));
      }
    });
  }

  void _emitInfo(int seq) {
    final p = Uint8List(15);
    final bd = ByteData.sublistView(p);
    p[0] = _paused ? 2 : 1;
    bd.setUint32(1, maxSlotBytes, Endian.little);
    bd.setUint16(5, chunkSize, Endian.little);
    bd.setUint16(7, windowSize, Endian.little);
    bd.setUint32(9, _buffer.length, Endian.little);
    bd.setUint16(13, _expectedSeq & 0xFFFF, Endian.little);
    _emitCtrl(OtaOpcode.info, seq, p);
  }

  void _emitAck(int seq, OtaStatus status) {
    final p = Uint8List(9);
    final bd = ByteData.sublistView(p);
    p[0] = status.code;
    bd.setUint32(1, _buffer.length, Endian.little);
    bd.setUint32(5, _expectedSeq, Endian.little);
    _emitCtrl(OtaOpcode.ack, seq, p);
  }

  void _emitResult(int seq, OtaStatus status) {
    _emitCtrl(OtaOpcode.result, seq, Uint8List.fromList([status.code]));
  }

  @override
  Future<void> sendControl(Uint8List frameBytes) async {
    final frame = OtaCtrlFrame.decode(frameBytes);
    switch (frame.opcode) {
      case OtaOpcode.begin:
        final bd = ByteData.sublistView(frame.payload);
        final sid = bd.getUint32(0, Endian.little);
        final total = bd.getUint32(4, Endian.little);
        final sha = frame.payload.sublist(8, 40);
        final mLen = frame.payload[40];
        final model = utf8.decode(frame.payload.sublist(41, 41 + mLen));
        if (model != deviceModel) {
          _emitResult(frame.seq, OtaStatus.modelIncompatible);
          return;
        }
        if (total <= 0 || total > maxSlotBytes) {
          _emitResult(frame.seq, OtaStatus.noSpace);
          return;
        }
        _sessionId = sid;
        _totalSize = total;
        _expectedSha256 = sha;
        _buffer.clear();
        _expectedSeq = 0;
        _windowCount = 0;
        _active = true;
        _paused = false;
        _verified = false;
        _emitInfo(frame.seq);
      case OtaOpcode.pause:
        _paused = true;
        _emitAck(frame.seq, OtaStatus.ok);
      case OtaOpcode.resume:
        final sid = ByteData.sublistView(frame.payload).getUint32(0, Endian.little);
        if (!_active || sid != _sessionId) {
          _emitResult(frame.seq, OtaStatus.sessionMismatch);
          return;
        }
        _paused = false;
        _windowCount = 0;
        _emitInfo(frame.seq);
      case OtaOpcode.abort:
        _active = false;
        _paused = false;
        _buffer.clear();
        _emitResult(frame.seq, OtaStatus.ok);
      case OtaOpcode.verify:
        if (!_active || _buffer.length != _totalSize || _expectedSha256 == null) {
          _emitResult(frame.seq, OtaStatus.notReady);
          return;
        }
        if (rejectSignature) {
          _emitResult(frame.seq, OtaStatus.signatureInvalid);
          return;
        }
        _verified = true;
        _emitResult(frame.seq, OtaStatus.ok);
      case OtaOpcode.commit:
        if (!_verified) {
          _emitResult(frame.seq, OtaStatus.badState);
          return;
        }
        _active = false;
        _emitResult(frame.seq, OtaStatus.ok);
      default:
        _emitResult(frame.seq, OtaStatus.badState);
    }
  }

  @override
  Future<void> sendData(Uint8List frameBytes) async {
    if (!_active || _paused) {
      _emitAck(0, OtaStatus.badState);
      return;
    }
    final df = OtaDataFrame.decode(frameBytes);
    if (df.seq != _expectedSeq) {
      _emitAck(_expectedSeq & 0xFFFF, OtaStatus.seqMismatch);
      return;
    }
    if (df.offset != _buffer.length) {
      _emitAck(_expectedSeq & 0xFFFF, OtaStatus.offsetMismatch);
      return;
    }
    _buffer.addAll(df.data);
    _expectedSeq += 1;
    _windowCount += 1;
    if (_windowCount >= windowSize || _buffer.length == _totalSize) {
      _windowCount = 0;
      _emitAck(df.seq & 0xFFFF, OtaStatus.ok);
    }
  }

  Uint8List get writtenBytes => Uint8List.fromList(_buffer);
}
