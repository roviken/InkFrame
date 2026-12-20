part of '../display_profiles.dart';

enum Dither { floyd, atkinson, bayer, none }

final class InkColor {
  final String name, label;
  final int argb;
  const InkColor(this.name, this.label, this.argb);
  Map<String, String> toJson() => {
        'name': name,
        'label': label,
        'hex': '#${argb.toRadixString(16).substring(2).toUpperCase()}'
      };
}

final class ColorProfile {
  final String id;
  final List<InkColor> inks;
  final List<Dither> methods;
  final List<double> weights;
  final String darkInk, lightInk;
  late final List<int> palette = List.unmodifiable(inks.map((v) => v.argb));
  int ink(String name) => inks.firstWhere((v) => v.name == name).argb;
  ColorProfile(this.id, List<InkColor> colors,
      {this.darkInk = 'black',
      this.lightInk = 'white',
      List<Dither> methods = Dither.values,
      List<double> weights = const [.30, .59, .11]})
      : inks = List.unmodifiable(colors),
        methods = List.unmodifiable(methods),
        weights = List.unmodifiable(weights) {
    final keys = inks.map((v) => v.name).toSet();
    if (id.isEmpty ||
        colors.length < 2 ||
        keys.length != colors.length ||
        palette.toSet().length != colors.length ||
        colors.any(
            (c) => c.name.isEmpty || c.label.isEmpty || c.argb >> 24 != 255) ||
        !keys.contains(darkInk) ||
        !keys.contains(lightInk) ||
        darkInk == lightInk ||
        methods.isEmpty ||
        methods.toSet().length != methods.length ||
        weights.length != 3 ||
        weights.any((v) => !v.isFinite || v <= 0))
      throw ArgumentError('Invalid color profile: $id');
  }
  Map<String, Object> toJson() => {
        'id': id,
        'color_count': inks.length,
        'palette': inks.map((e) => e.toJson()).toList(),
        'weights': weights,
        'dither': methods.map((e) => e.name).toList(),
        'dark_ink': darkInk,
        'light_ink': lightInk
      };
}
