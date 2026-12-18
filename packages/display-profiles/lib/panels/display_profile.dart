part of '../display_profiles.dart';

final class PixelEncoding {
  final String format;
  final int version;
  final int? bitDepth;
  PixelEncoding(this.format, this.version, {this.bitDepth}) {
    if (format.isEmpty || version < 1 || (bitDepth != null && bitDepth! < 1))
      throw ArgumentError('Invalid encoding');
  }
  Map<String, Object?> toJson() =>
      {'format': format, 'version': version, 'bit_depth': bitDepth};
}

final class PanelDriver {
  final String ic, adapterId;
  PanelDriver(this.ic, this.adapterId) {
    if (ic.isEmpty || adapterId.isEmpty)
      throw ArgumentError('Missing driver identity');
  }
  Map<String, String> toJson() => {'ic': ic, 'adapter_id': adapterId};
}

/// Only catalog members can be negotiated. Detached profiles are useful for
/// offline rendering, tests and experiments, never for enabling real hardware.
final class DisplayProfile {
  final String id;
  final DisplaySize display;
  final ColorProfile colors;
  final PixelEncoding? encoding;
  final PanelDriver? driver;
  final bool verified;
  DisplayProfile.preview(this.id, this.display, this.colors)
      : encoding = null,
        driver = null,
        verified = false {
    if (id.isEmpty) throw ArgumentError('Missing profile id');
  }
  DisplayProfile.validated(
      this.id, this.display, this.colors, this.encoding, this.driver)
      : verified = true {
    if (id.isEmpty || encoding == null || driver == null)
      throw ArgumentError('Incomplete hardware profile');
  }
  int get width => display.width;
  int get height => display.height;
  List<int> get palette => colors.palette;
  String get label => 'Display ${colors.id}';
  String get description =>
      'InkFrame ${display.inches}″ · ${colors.id} · ${palette.length} 色';
  Map<String, Object?> toJson() => {
        'profile_id': id,
        'display': display.toJson(),
        'color_profile': colors.toJson(),
        'encoding': encoding?.toJson(),
        'driver': driver?.toJson(),
        'verified': verified
      };

  static final _size = DisplaySize(400, 300, 4.2);
  static const _base = [
    InkColor('black', '黑', 0xff171717),
    InkColor('white', '白', 0xfffaf7e8),
    InkColor('red', '红', 0xffde3832)
  ];
  static final c3 =
      DisplayProfile.preview('epaper_4_2_c3', _size, ColorProfile('C3', _base));
  static final c4 = DisplayProfile.preview(
      'epaper_4_2_c4',
      _size,
      ColorProfile(
          'C4', [..._base, const InkColor('yellow', '黄', 0xfff2c72b)]));
  static final values = List<DisplayProfile>.unmodifiable([c3, c4]);
  static DisplayProfile resolve(String key) {
    final id = {'c3': c3.id, 'c4': c4.id}[key] ?? key;
    return values.firstWhere((p) => p.id == id,
        orElse: () => throw FormatException('Unknown display profile: $key'));
  }
}
