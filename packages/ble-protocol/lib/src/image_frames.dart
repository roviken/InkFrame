import 'dart:typed_data';

import 'ota_frames.dart';

enum ImgOpcode {
  begin(0x11),
  beginBwr(0x18),
  info(0x12),
  data(0x13),
  ack(0x14),
  commit(0x15),
  abort(0x16),
  result(0x17);

  final int code;
  const ImgOpcode(this.code);

  static ImgOpcode? fromCode(int code) {
    for (final op in values) {
      if (op.code == code) return op;
    }
    return null;
  }
}

enum ImgStatus {
  ok(0x00),
  busy(0x01),
  badSize(0x02),
  crcMismatch(0x03),
  seqMismatch(0x04),
  offsetMismatch(0x05),
  displayFail(0x06),
  badState(0x07);

  final int code;
  const ImgStatus(this.code);

  static ImgStatus fromCode(int code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return ImgStatus.badState;
  }
}

final class ImgCtrlFrame {
  static const int magic0 = 0x49;
  static const int magic1 = 0x4D; // 'IM'
  static const int headerSize = 7;
  static const int crcSize = 4;

  final ImgOpcode opcode;
  final int seq;
  final Uint8List payload;

  const ImgCtrlFrame(this.opcode, this.seq, this.payload);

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

  static ImgCtrlFrame decode(Uint8List buf) {
    if (buf.length < headerSize + crcSize ||
        buf[0] != magic0 ||
        buf[1] != magic1) {
      throw const FormatException('Invalid IMG control frame header');
    }
    final bd = ByteData.sublistView(buf);
    final len = bd.getUint16(5, Endian.little);
    if (buf.length != headerSize + len + crcSize) {
      throw const FormatException('Invalid IMG control frame length');
    }
    final expectedCrc = bd.getUint32(headerSize + len, Endian.little);
    final actualCrc = otaCrc32(buf, headerSize + len);
    if (expectedCrc != actualCrc) {
      throw const FormatException('IMG control frame CRC mismatch');
    }
    final op = ImgOpcode.fromCode(buf[2]);
    if (op == null) {
      throw FormatException('Unknown IMG opcode: ${buf[2]}');
    }
    return ImgCtrlFrame(
      op,
      bd.getUint16(3, Endian.little),
      buf.sublist(headerSize, headerSize + len),
    );
  }
}

final class ImgDataFrame {
  static const int headerSize = 11;
  static const int crcSize = 4;

  final int seq;
  final int offset;
  final Uint8List data;

  const ImgDataFrame(this.seq, this.offset, this.data);

  Uint8List encode() {
    final out = Uint8List(headerSize + data.length + crcSize);
    final bd = ByteData.sublistView(out);
    out[0] = ImgOpcode.data.code;
    bd.setUint32(1, seq, Endian.little);
    bd.setUint32(5, offset, Endian.little);
    bd.setUint16(9, data.length, Endian.little);
    out.setRange(headerSize, headerSize + data.length, data);
    final crc = otaCrc32(out, headerSize + data.length);
    bd.setUint32(headerSize + data.length, crc, Endian.little);
    return out;
  }

  static ImgDataFrame decode(Uint8List buf) {
    if (buf.length < headerSize + crcSize || buf[0] != ImgOpcode.data.code) {
      throw const FormatException('Invalid IMG data frame header');
    }
    final bd = ByteData.sublistView(buf);
    final len = bd.getUint16(9, Endian.little);
    if (buf.length != headerSize + len + crcSize) {
      throw const FormatException('Invalid IMG data frame length');
    }
    final expectedCrc = bd.getUint32(headerSize + len, Endian.little);
    final actualCrc = otaCrc32(buf, headerSize + len);
    if (expectedCrc != actualCrc) {
      throw const FormatException('IMG data frame CRC mismatch');
    }
    return ImgDataFrame(
      bd.getUint32(1, Endian.little),
      bd.getUint32(5, Endian.little),
      buf.sublist(headerSize, headerSize + len),
    );
  }
}

final class ImgSessionInfo {
  final int maxFrameBytes;
  final int chunkSize;
  final int windowSize;

  const ImgSessionInfo({
    required this.maxFrameBytes,
    required this.chunkSize,
    required this.windowSize,
  });

  factory ImgSessionInfo.fromPayload(Uint8List p) {
    if (p.length < 8) throw const FormatException('Invalid IMG_INFO payload');
    final bd = ByteData.sublistView(p);
    return ImgSessionInfo(
      maxFrameBytes: bd.getUint32(0, Endian.little),
      chunkSize: bd.getUint16(4, Endian.little),
      windowSize: bd.getUint16(6, Endian.little),
    );
  }
}

final class ImgAck {
  final ImgStatus status;
  final int ackedOffset;
  final int nextSeq;

  const ImgAck(this.status, this.ackedOffset, this.nextSeq);

  factory ImgAck.fromPayload(Uint8List p) {
    if (p.length < 9) throw const FormatException('Invalid IMG_ACK payload');
    final bd = ByteData.sublistView(p);
    return ImgAck(
      ImgStatus.fromCode(p[0]),
      bd.getUint32(1, Endian.little),
      bd.getUint32(5, Endian.little),
    );
  }
}

Uint8List encodeImgBeginPayload({
  required int totalSize,
  required int frameCrc32,
  required int width,
  required int height,
}) {
  final out = Uint8List(12);
  final bd = ByteData.sublistView(out);
  bd.setUint32(0, totalSize, Endian.little);
  bd.setUint32(4, frameCrc32, Endian.little);
  bd.setUint16(8, width, Endian.little);
  bd.setUint16(10, height, Endian.little);
  return out;
}
