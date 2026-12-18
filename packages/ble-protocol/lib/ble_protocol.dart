import 'dart:convert';
import 'package:display_profiles/display_profiles.dart';

export 'src/ble_image_transport.dart';
export 'src/ble_ota_transport.dart';
export 'src/image_frames.dart';
export 'src/ota_frames.dart';

/// Each transport supplies a complete UTF-8 capability message. BLE GATT
/// fragmentation, device selection and pairing belong to the transport.
abstract interface class CapabilityTransport {
  Future<List<int>> readCapabilities();
}

final class DeviceCapabilities {
  final DisplayProfile panel;
  final int maxChunk, maxFrame;
  final bool canPrint;
  const DeviceCapabilities._(
      this.panel, this.maxChunk, this.maxFrame, this.canPrint);

  static DeviceCapabilities parse(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > 4096)
      throw const FormatException('Invalid capabilities size');
    final m = jsonDecode(utf8.decode(bytes));
    if (m is! Map<String, dynamic> ||
        m['protocol'] is! int ||
        m['protocol'] != 1 ||
        m['profile_id'] is! String ||
        m['max_chunk'] is! int ||
        m['max_frame'] is! int ||
        m['width'] is! int ||
        m['height'] is! int ||
        m['color_count'] is! int ||
        m['print'] is! bool)
      throw const FormatException('Invalid capability message');
    final panel = DisplayProfile.resolve(m['profile_id']);
    final int chunk = m['max_chunk'], frame = m['max_frame'];
    if (m['profile_id'] != panel.id ||
        m['width'] != panel.width ||
        m['height'] != panel.height ||
        m['color_id'] != panel.colors.id ||
        m['color_count'] != panel.palette.length ||
        chunk < 1 ||
        chunk > 65535 ||
        chunk > frame ||
        frame > 0x7fffffff ||
        m['encoding'] != panel.encoding?.format ||
        m['encoding_version'] != panel.encoding?.version ||
        m['adapter_id'] != panel.driver?.adapterId)
      throw const FormatException('Incompatible device');
    if (m['print'] &&
        (!panel.verified || panel.encoding == null || panel.driver == null))
      throw const FormatException('Unverified print claim');
    return DeviceCapabilities._(panel, chunk, frame, m['print']);
  }

  void requirePrintable(DisplayProfile selected, int length) {
    if (!canPrint || panel != selected || length < 1 || length > maxFrame)
      throw StateError('Cannot send this frame');
  }
}

Future<DeviceCapabilities> negotiate(CapabilityTransport transport) async =>
    DeviceCapabilities.parse(
        await transport.readCapabilities().timeout(const Duration(seconds: 5)));
