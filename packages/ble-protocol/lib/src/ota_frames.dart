import 'dart:convert';
import 'dart:typed_data';

enum OtaOpcode {
  begin(0x01),
  info(0x02),
  data(0x03),
  ack(0x04),
  progress(0x05),
  pause(0x06),
  resume(0x07),
  abort(0x08),
  verify(0x09),
  commit(0x0A),
  result(0x0B);

  final int code;
  const OtaOpcode(this.code);

  static OtaOpcode? fromCode(int code) {
    for (final op in values) {
      if (op.code == code) return op;
    }
    return null;
  }
}

enum OtaStatus {
  ok(0x00),
  busy(0x01),
  noSpace(0x02),
  badState(0x03),
  crcMismatch(0x04),
  seqMismatch(0x05),
  offsetMismatch(0x06),
  sha256Mismatch(0x07),
  signatureInvalid(0x08),
  modelIncompatible(0x09),
  flashWrite(0x0A),
  sessionMismatch(0x0B),
  notReady(0x0C);

  final int code;
  const OtaStatus(this.code);

  static OtaStatus fromCode(int code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return OtaStatus.badState;
  }
}

int otaCrc32(List<int> data, [int? length]) {
  final n = length ?? data.length;
  var crc = 0xFFFFFFFF;
  for (var i = 0; i < n; i++) {
    crc ^= data[i] & 0xFF;
    for (var b = 0; b < 8; b++) {
      final mask = (crc & 1) != 0 ? 0xEDB88320 : 0;
      crc = (crc >>> 1) ^ mask;
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

final class OtaCtrlFrame {
  static const int magic0 = 0x49;
  static const int magic1 = 0x46;
  static const int headerSize = 7;
  static const int crcSize = 4;

  final OtaOpcode opcode;
  final int seq;
  final Uint8List payload;

  const OtaCtrlFrame(this.opcode, this.seq, this.payload);

  Uint8List encode() {
    final out = Uint8List(headerSize + payload.length + crcSize);
    final bd = ByteData.sublistView(out);
    out[0] = magic0;
    out[1] = magic1;
    out[2] = opcode.code;
    bd.setUint16(3, seq & 0xFFFF, Endian.little);
    bd.setUint16(5, payload.length, Endian.little);
    out.setRange(headerSize, headerSize + payload.length, payload);
    final crc = otaCrc32(out, headerSize + payload.length);
    bd.setUint32(headerSize + payload.length, crc, Endian.little);
    return out;
  }

  static OtaCtrlFrame decode(Uint8List buf) {
    if (buf.length < headerSize + crcSize ||
        buf[0] != magic0 ||
        buf[1] != magic1) {
      throw const FormatException('Invalid OTA control frame header');
    }
    final bd = ByteData.sublistView(buf);
    final len = bd.getUint16(5, Endian.little);
    if (buf.length != headerSize + len + crcSize) {
      throw const FormatException('Invalid OTA control frame length');
    }
    final expectedCrc = bd.getUint32(headerSize + len, Endian.little);
    final actualCrc = otaCrc32(buf, headerSize + len);
    if (expectedCrc != actualCrc) {
      throw const FormatException('OTA control frame CRC mismatch');
    }
    final op = OtaOpcode.fromCode(buf[2]);
    if (op == null) {
      throw FormatException('Unknown OTA opcode: ${buf[2]}');
    }
    return OtaCtrlFrame(
      op,
      bd.getUint16(3, Endian.little),
      buf.sublist(headerSize, headerSize + len),
    );
  }
}

final class OtaDataFrame {
  static const int headerSize = 11;
  static const int crcSize = 4;

  final int seq;
  final int offset;
  final Uint8List data;

  const OtaDataFrame(this.seq, this.offset, this.data);

  Uint8List encode() {
    final out = Uint8List(headerSize + data.length + crcSize);
    final bd = ByteData.sublistView(out);
    out[0] = OtaOpcode.data.code;
    bd.setUint32(1, seq, Endian.little);
    bd.setUint32(5, offset, Endian.little);
    bd.setUint16(9, data.length, Endian.little);
    out.setRange(headerSize, headerSize + data.length, data);
    final crc = otaCrc32(out, headerSize + data.length);
    bd.setUint32(headerSize + data.length, crc, Endian.little);
    return out;
  }

  static OtaDataFrame decode(Uint8List buf) {
    if (buf.length < headerSize + crcSize || buf[0] != OtaOpcode.data.code) {
      throw const FormatException('Invalid OTA data frame header');
    }
    final bd = ByteData.sublistView(buf);
    final len = bd.getUint16(9, Endian.little);
    if (buf.length != headerSize + len + crcSize) {
      throw const FormatException('Invalid OTA data frame length');
    }
    final expectedCrc = bd.getUint32(headerSize + len, Endian.little);
    final actualCrc = otaCrc32(buf, headerSize + len);
    if (expectedCrc != actualCrc) {
      throw const FormatException('OTA data frame CRC mismatch');
    }
    return OtaDataFrame(
      bd.getUint32(1, Endian.little),
      bd.getUint32(5, Endian.little),
      buf.sublist(headerSize, headerSize + len),
    );
  }
}

final class OtaSessionInfo {
  final int state;
  final int maxSlotBytes;
  final int chunkSize;
  final int windowSize;
  final int receivedBytes;
  final int nextSeq;

  const OtaSessionInfo({
    required this.state,
    required this.maxSlotBytes,
    required this.chunkSize,
    required this.windowSize,
    required this.receivedBytes,
    required this.nextSeq,
  });

  factory OtaSessionInfo.fromPayload(Uint8List p) {
    if (p.length < 15) {
      throw const FormatException('Invalid OTA_INFO payload');
    }
    final bd = ByteData.sublistView(p);
    return OtaSessionInfo(
      state: p[0],
      maxSlotBytes: bd.getUint32(1, Endian.little),
      chunkSize: bd.getUint16(5, Endian.little),
      windowSize: bd.getUint16(7, Endian.little),
      receivedBytes: bd.getUint32(9, Endian.little),
      nextSeq: bd.getUint16(13, Endian.little),
    );
  }
}

final class OtaAck {
  final OtaStatus status;
  final int ackedOffset;
  final int nextSeq;

  const OtaAck(this.status, this.ackedOffset, this.nextSeq);

  factory OtaAck.fromPayload(Uint8List p) {
    if (p.length < 9) throw const FormatException('Invalid OTA_ACK payload');
    final bd = ByteData.sublistView(p);
    return OtaAck(
      OtaStatus.fromCode(p[0]),
      bd.getUint32(1, Endian.little),
      bd.getUint32(5, Endian.little),
    );
  }
}

Uint8List encodeOtaBeginPayload({
  required int sessionId,
  required int totalSize,
  required Uint8List sha256Bytes,
  required String model,
  required Uint8List signatureBytes,
}) {
  if (sha256Bytes.length != 32) {
    throw ArgumentError('sha256Bytes must be 32 bytes');
  }
  final modelBytes = utf8.encode(model);
  final out = Uint8List(
      4 + 4 + 32 + 1 + modelBytes.length + 2 + signatureBytes.length);
  final bd = ByteData.sublistView(out);
  bd.setUint32(0, sessionId, Endian.little);
  bd.setUint32(4, totalSize, Endian.little);
  out.setRange(8, 40, sha256Bytes);
  out[40] = modelBytes.length;
  out.setRange(41, 41 + modelBytes.length, modelBytes);
  final sigOff = 41 + modelBytes.length;
  bd.setUint16(sigOff, signatureBytes.length, Endian.little);
  out.setRange(sigOff + 2, sigOff + 2 + signatureBytes.length, signatureBytes);
  return out;
}
