import 'dart:async';
import 'dart:typed_data';

import 'control_inbox.dart';
import 'image_frames.dart';
import 'ota_frames.dart';

abstract interface class ImageTransport {
  Stream<ImgCtrlFrame> get controlStream;
  Future<void> sendControl(Uint8List frameBytes);
  Future<void> sendData(Uint8List frameBytes);
}

class ImageTransferException implements Exception {
  final String message;
  final ImgStatus? status;
  const ImageTransferException(this.message, [this.status]);
  @override
  String toString() => 'ImageTransferException($status): $message';
}

class BleImageTransport {
  final ImageTransport transport;
  final Duration ackTimeout;
  final Duration refreshTimeout;
  final int maxRetries;

  bool _aborted = false;

  BleImageTransport(
    this.transport, {
    this.ackTimeout = const Duration(seconds: 3),
    this.refreshTimeout = const Duration(seconds: 45),
    this.maxRetries = 3,
  });

  void requestAbort() => _aborted = true;

  Future<void> _bestEffortAbort(ControlInbox<ImgCtrlFrame> inbox) async {
    try {
      await transport.sendControl(
        ImgCtrlFrame(ImgOpcode.abort, 1, Uint8List(0)).encode(),
      );
      await inbox.nextMatching((f) => f.opcode == ImgOpcode.result, ackTimeout);
    } catch (_) {
      // Preserve the primary transfer error if abort cannot be acknowledged.
    }
  }

  Future<void> sendFrame({
    required Uint8List encodedBytes,
    bool bwrPlanes = false,
    int width = 400,
    int height = 300,
    void Function(int sentBytes, int totalBytes)? onProgress,
    void Function()? onRefreshing,
  }) async {
    _aborted = false;
    final total = encodedBytes.length;
    final frameCrc = otaCrc32(encodedBytes);
    final inbox = ControlInbox<ImgCtrlFrame>(transport.controlStream);
    var sessionOpen = false;

    try {
      await transport.sendControl(
        ImgCtrlFrame(
          bwrPlanes ? ImgOpcode.beginBwr : ImgOpcode.begin,
          1,
          encodeImgBeginPayload(
            totalSize: total,
            frameCrc32: frameCrc,
            width: width,
            height: height,
          ),
        ).encode(),
      );
      final ImgCtrlFrame beginResp;
      try {
        beginResp = await inbox.nextMatching(
          (f) => f.opcode == ImgOpcode.info || f.opcode == ImgOpcode.result,
          ackTimeout,
        );
      } on TimeoutException {
        await _bestEffortAbort(inbox);
        rethrow;
      }
      if (beginResp.opcode == ImgOpcode.result) {
        final st = beginResp.payload.isEmpty
            ? ImgStatus.badState
            : ImgStatus.fromCode(beginResp.payload[0]);
        throw ImageTransferException('Device rejected image transfer', st);
      }

      sessionOpen = true;
      final session = ImgSessionInfo.fromPayload(beginResp.payload);
      final chunkSize = session.chunkSize;
      if (chunkSize < 1) {
        throw ImageTransferException(
          'Invalid image chunk size: $chunkSize',
          ImgStatus.badSize,
        );
      }
      final windowSize = session.windowSize < 1 ? 1 : session.windowSize;

      var offset = 0;
      var seq = 0;
      int? lastNackOffset;
      int? lastNackSeq;

      while (offset < total) {
        if (_aborted) {
          sessionOpen = false;
          await _bestEffortAbort(inbox);
          throw const ImageTransferException(
            'Image transfer cancelled',
            ImgStatus.ok,
          );
        }

        var attempt = 0;
        while (true) {
          if (_aborted) {
            sessionOpen = false;
            await _bestEffortAbort(inbox);
            throw const ImageTransferException(
              'Image transfer cancelled',
              ImgStatus.ok,
            );
          }

          final windowStartOffset = offset;
          final windowStartSeq = seq;
          final rem = windowSize - (windowStartSeq % windowSize);
          final maxPackets = rem == 0 ? windowSize : rem;
          var sentInWindow = 0;
          var curOffset = windowStartOffset;
          var curSeq = windowStartSeq;
          final sentEnds = <int, int>{};

          while (sentInWindow < maxPackets && curOffset < total) {
            if (_aborted) {
              sessionOpen = false;
              await _bestEffortAbort(inbox);
              throw const ImageTransferException(
                'Image transfer cancelled',
                ImgStatus.ok,
              );
            }
            final end = (curOffset + chunkSize > total)
                ? total
                : curOffset + chunkSize;
            final chunk = encodedBytes.sublist(curOffset, end);
            await transport.sendData(
              ImgDataFrame(curSeq, curOffset, chunk).encode(),
            );
            curOffset = end;
            curSeq += 1;
            sentEnds[curSeq] = curOffset;
            sentInWindow += 1;
          }

          final attemptWatch = Stopwatch()..start();
          var advanced = false;
          var retryNow = false;
          while (!advanced && !retryNow) {
            final remaining = ackTimeout - attemptWatch.elapsed;
            if (remaining <= Duration.zero) {
              attempt += 1;
              if (attempt > maxRetries) {
                throw const ImageTransferException(
                  'Image ACK timeout exceeded',
                );
              }
              lastNackOffset = windowStartOffset;
              lastNackSeq = windowStartSeq;
              retryNow = true;
              break;
            }
            try {
              final resp = await inbox.nextMatching(
                (f) =>
                    f.opcode == ImgOpcode.ack || f.opcode == ImgOpcode.result,
                remaining,
              );
              if (resp.opcode == ImgOpcode.result) {
                sessionOpen = false;
                final st = resp.payload.isEmpty
                    ? ImgStatus.badState
                    : ImgStatus.fromCode(resp.payload[0]);
                throw ImageTransferException(
                  'Device aborted image transfer',
                  st,
                );
              }
              final ack = ImgAck.fromPayload(resp.payload);
              if (ack.status == ImgStatus.badState) {
                sessionOpen = false;
                throw ImageTransferException(
                  'Device rejected image data frame',
                  ack.status,
                );
              }
              if (ack.ackedOffset < windowStartOffset ||
                  ack.nextSeq < windowStartSeq) {
                // Stale ACK from an earlier window.
                continue;
              }
              final validForward =
                  ack.ackedOffset > windowStartOffset &&
                  ack.ackedOffset <= curOffset &&
                  ack.nextSeq > windowStartSeq &&
                  ack.nextSeq <= curSeq &&
                  sentEnds[ack.nextSeq] == ack.ackedOffset;
              if (validForward) {
                offset = ack.ackedOffset;
                seq = ack.nextSeq;
                onProgress?.call(offset, total);
                if (ack.status == ImgStatus.ok) {
                  lastNackOffset = null;
                  lastNackSeq = null;
                } else {
                  lastNackOffset = offset;
                  lastNackSeq = seq;
                }
                advanced = true;
                break;
              }
              if (ack.status == ImgStatus.ok &&
                  ack.ackedOffset == windowStartOffset &&
                  ack.nextSeq == windowStartSeq) {
                // Duplicate OK ACK from the previous window.
                continue;
              }
              if (ack.ackedOffset == windowStartOffset &&
                  ack.nextSeq == windowStartSeq) {
                if (lastNackOffset == windowStartOffset &&
                    lastNackSeq == windowStartSeq) {
                  // Ignore delayed duplicate NACK while waiting for this retry.
                  continue;
                }
                attempt += 1;
                if (attempt > maxRetries) {
                  throw ImageTransferException(
                    'Image transfer failed after $maxRetries retries',
                    ack.status,
                  );
                }
                lastNackOffset = windowStartOffset;
                lastNackSeq = windowStartSeq;
                retryNow = true;
                break;
              }
              // Inconsistent or out-of-range ACK payload; ignore until deadline.
            } on TimeoutException {
              attempt += 1;
              if (attempt > maxRetries) {
                throw const ImageTransferException(
                  'Image ACK timeout exceeded',
                );
              }
              lastNackOffset = windowStartOffset;
              lastNackSeq = windowStartSeq;
              retryNow = true;
              break;
            }
          }
          if (advanced) break;
        }
      }

      sessionOpen = false;
      onRefreshing?.call();
      await transport.sendControl(
        ImgCtrlFrame(ImgOpcode.commit, 2, Uint8List(0)).encode(),
      );
      final commitResp = await inbox.nextMatching(
        (f) => f.opcode == ImgOpcode.result,
        refreshTimeout,
      );
      final st = commitResp.payload.isEmpty
          ? ImgStatus.badState
          : ImgStatus.fromCode(commitResp.payload[0]);
      if (st != ImgStatus.ok) {
        throw ImageTransferException('Display refresh failed', st);
      }
    } catch (_) {
      if (sessionOpen) {
        await _bestEffortAbort(inbox);
      }
      rethrow;
    } finally {
      _aborted = false;
      await inbox.dispose();
    }
  }
}

class SimulatedImageTransport implements ImageTransport {
  final int maxFrameBytes;
  final int chunkSize;
  final int windowSize;

  final _ctrlController = StreamController<ImgCtrlFrame>.broadcast();
  final _buffer = <int>[];

  int _totalSize = 0;
  int _expectedCrc = 0;
  int _expectedSeq = 0;
  bool _active = false;

  SimulatedImageTransport({
    this.maxFrameBytes = 30000,
    this.chunkSize = 200,
    this.windowSize = 4,
  });

  @override
  Stream<ImgCtrlFrame> get controlStream => _ctrlController.stream;

  void _emitCtrl(ImgOpcode op, int seq, Uint8List payload) {
    scheduleMicrotask(() {
      if (!_ctrlController.isClosed) {
        _ctrlController.add(ImgCtrlFrame(op, seq, payload));
      }
    });
  }

  @override
  Future<void> sendControl(Uint8List frameBytes) async {
    final frame = ImgCtrlFrame.decode(frameBytes);
    switch (frame.opcode) {
      case ImgOpcode.beginBwr:
      case ImgOpcode.begin:
        final bd = ByteData.sublistView(frame.payload);
        final total = bd.getUint32(0, Endian.little);
        final crc = bd.getUint32(4, Endian.little);
        if (total <= 0 || total > maxFrameBytes) {
          _emitCtrl(
            ImgOpcode.result,
            frame.seq,
            Uint8List.fromList([ImgStatus.badSize.code]),
          );
          return;
        }
        _totalSize = total;
        _expectedCrc = crc;
        _buffer.clear();
        _expectedSeq = 0;
        _active = true;
        final info = Uint8List(8);
        final ibd = ByteData.sublistView(info);
        ibd.setUint32(0, maxFrameBytes, Endian.little);
        ibd.setUint16(4, chunkSize, Endian.little);
        ibd.setUint16(6, windowSize, Endian.little);
        _emitCtrl(ImgOpcode.info, frame.seq, info);
      case ImgOpcode.abort:
        _active = false;
        _buffer.clear();
        _emitCtrl(
          ImgOpcode.result,
          frame.seq,
          Uint8List.fromList([ImgStatus.ok.code]),
        );
      case ImgOpcode.commit:
        if (!_active || _buffer.length != _totalSize) {
          _emitCtrl(
            ImgOpcode.result,
            frame.seq,
            Uint8List.fromList([ImgStatus.badState.code]),
          );
          return;
        }
        final actualCrc = otaCrc32(_buffer);
        _active = false;
        if (actualCrc != _expectedCrc) {
          _emitCtrl(
            ImgOpcode.result,
            frame.seq,
            Uint8List.fromList([ImgStatus.crcMismatch.code]),
          );
          return;
        }
        _emitCtrl(
          ImgOpcode.result,
          frame.seq,
          Uint8List.fromList([ImgStatus.ok.code]),
        );
      default:
        _emitCtrl(
          ImgOpcode.result,
          frame.seq,
          Uint8List.fromList([ImgStatus.badState.code]),
        );
    }
  }

  @override
  Future<void> sendData(Uint8List frameBytes) async {
    if (!_active) {
      final p = Uint8List(9);
      p[0] = ImgStatus.badState.code;
      _emitCtrl(ImgOpcode.ack, 0, p);
      return;
    }
    final df = ImgDataFrame.decode(frameBytes);
    if (df.seq < _expectedSeq) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = ImgStatus.ok.code;
      bd.setUint32(1, _buffer.length, Endian.little);
      bd.setUint32(5, _expectedSeq, Endian.little);
      _emitCtrl(ImgOpcode.ack, (_expectedSeq - 1) & 0xFFFF, p);
      return;
    }
    if (df.seq > _expectedSeq) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = ImgStatus.seqMismatch.code;
      bd.setUint32(1, _buffer.length, Endian.little);
      bd.setUint32(5, _expectedSeq, Endian.little);
      _emitCtrl(ImgOpcode.ack, _expectedSeq & 0xFFFF, p);
      return;
    }
    if (df.offset != _buffer.length ||
        df.data.isEmpty ||
        df.data.length > _totalSize - _buffer.length) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = ImgStatus.offsetMismatch.code;
      bd.setUint32(1, _buffer.length, Endian.little);
      bd.setUint32(5, _expectedSeq, Endian.little);
      _emitCtrl(ImgOpcode.ack, _expectedSeq & 0xFFFF, p);
      return;
    }
    _buffer.addAll(df.data);
    _expectedSeq += 1;
    if ((_expectedSeq % windowSize) == 0 || _buffer.length == _totalSize) {
      final p = Uint8List(9);
      final bd = ByteData.sublistView(p);
      p[0] = ImgStatus.ok.code;
      bd.setUint32(1, _buffer.length, Endian.little);
      bd.setUint32(5, _expectedSeq, Endian.little);
      _emitCtrl(ImgOpcode.ack, df.seq & 0xFFFF, p);
    }
  }

  Uint8List get writtenBytes => Uint8List.fromList(_buffer);
}
