import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal ZIP archive reader supporting STORE (0) and DEFLATE (8).
Map<String, Uint8List> readZipEntries(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  // Find End of Central Directory (0x06054b50)
  var eocdOffset = -1;
  final minOffset = bytes.length - 65557 < 0 ? 0 : bytes.length - 65557;
  for (var i = bytes.length - 22; i >= minOffset; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) {
    throw const FormatException('Invalid ZIP: EOCD not found');
  }

  final entryCount = bd.getUint16(eocdOffset + 10, Endian.little);
  final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);

  final entries = <String, Uint8List>{};
  var cursor = cdOffset;
  for (var i = 0; i < entryCount; i++) {
    if (cursor + 46 > bytes.length ||
        bd.getUint32(cursor, Endian.little) != 0x02014b50) {
      throw const FormatException('Invalid ZIP: corrupt central directory');
    }
    final method = bd.getUint16(cursor + 10, Endian.little);
    final compressedSize = bd.getUint32(cursor + 20, Endian.little);
    final uncompressedSize = bd.getUint32(cursor + 24, Endian.little);
    final nameLen = bd.getUint16(cursor + 28, Endian.little);
    final extraLen = bd.getUint16(cursor + 30, Endian.little);
    final commentLen = bd.getUint16(cursor + 32, Endian.little);
    final localHeaderOffset = bd.getUint32(cursor + 42, Endian.little);

    final name = utf8.decode(bytes.sublist(cursor + 46, cursor + 46 + nameLen));
    cursor += 46 + nameLen + extraLen + commentLen;

    if (localHeaderOffset + 30 > bytes.length ||
        bd.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
      throw const FormatException('Invalid ZIP: corrupt local file header');
    }
    final lNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
    final lExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
    final dataStart = localHeaderOffset + 30 + lNameLen + lExtraLen;
    final dataEnd = dataStart + compressedSize;
    if (dataEnd > bytes.length) {
      throw const FormatException('Invalid ZIP: entry exceeds file length');
    }

    final raw = bytes.sublist(dataStart, dataEnd);
    final Uint8List content;
    if (method == 0) {
      content = raw;
    } else if (method == 8) {
      content = Uint8List.fromList(ZLibDecoder(raw: true).convert(raw));
    } else {
      throw FormatException('Unsupported ZIP compression method: $method');
    }

    if (content.length != uncompressedSize) {
      throw FormatException('ZIP entry $name size mismatch');
    }
    entries[name] = content;
  }
  return entries;
}
