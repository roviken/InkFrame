part of '../display_profiles.dart';

final class DisplaySize {
  final int width, height;
  final double inches;
  DisplaySize(this.width, this.height, this.inches) {
    if (width <= 0 || height <= 0 || !inches.isFinite || inches <= 0)
      throw ArgumentError('Invalid panel size');
  }
  String get resolution => '$width × $height';
  Map<String, Object> toJson() =>
      {'width': width, 'height': height, 'size_inch': inches};
}
