import 'dart:typed_data';
import 'package:display_profiles/display_profiles.dart';

/// Implement only after validating the panel's bit order, planes, row stride
/// and color codes. A palette offset is never a wire value.
abstract interface class FrameEncoder {
  String get format;
  int get version;
  Uint8List encode(DisplayProfile panel, Uint8List quantizedRgba);
}

final class EncoderRegistry {
  final Map<(String, int), FrameEncoder> _entries = {};
  EncoderRegistry(Iterable<FrameEncoder> entries) {
    for (final e in entries) {
      final key = (e.format, e.version);
      if (_entries.containsKey(key)) throw ArgumentError('Duplicate encoder');
      _entries[key] = e;
    }
  }
  Uint8List encode(DisplayProfile panel, Uint8List frame) {
    final spec = panel.encoding;
    if (!DisplayProfile.values.contains(panel) ||
        !panel.verified ||
        spec == null) throw StateError('Unverified panel');
    if (frame.length != panel.width * panel.height * 4)
      throw ArgumentError('Frame length mismatch');
    final encoder = _entries[(spec.format, spec.version)];
    if (encoder == null)
      throw UnsupportedError('No encoder for ${spec.format} v${spec.version}');
    return encoder.encode(panel, frame);
  }
}
