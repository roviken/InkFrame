import 'dart:convert';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'package:inkframe_studio/artwork.dart';

void main() {
  test(
      'only current previews are listed, legacy aliases and calibration migrate',
      () {
    expect(DisplayProfile.values.map((p) => p.id),
        ['epaper_4_2_c3', 'epaper_4_2_c4']);
    for (final p in DisplayProfile.values) {
      expect(p.verified, false);
      expect(p.encoding, isNull);
      expect(p.driver, isNull);
      final key = p.colors.id.toLowerCase();
      final values = p.palette.reversed.toList();
      final legacy = Artwork().toJson()
        ..remove('profile_id')
        ..['profile'] = key
        ..['calibration'] = {key: values};
      final migrated = Artwork.fromJson(legacy, null);
      expect(migrated.profile, same(p));
      expect(migrated.palette, values);
      expect(migrated.toJson()['profile_id'], p.id);
      expect(Artwork.fromJson(migrated.toJson(), null).palette, values);
      expect(
          () => EncoderRegistry([]).encode(p, Uint8List(0)), throwsStateError);
    }
    expect(() => DisplayProfile.resolve('unknown'), throwsFormatException);
  });
  test('synthetic color counts and odd dimensions work without catalog entries',
      () {
    for (final n in [2, 6, 7]) {
      final colors = ColorProfile('test', [
        const InkColor('white', 'W', 0xffffffff),
        const InkColor('black', 'B', 0xff000000),
        for (int i = 2; i < n; i++)
          InkColor('ink$i', 'I$i', 0xff000000 + i * 0x202020)
      ]);
      final p =
          DisplayProfile.preview('fixture', DisplaySize(11, 5, 1), colors);
      final bytes =
          Uint8List.fromList(List.generate(11 * 5 * 4, (i) => i % 256));
      for (final method in colors.methods) {
        final result = convertFrame(bytes, p, method);
        expect(result.length, bytes.length);
        for (int i = 0; i < result.length; i += 4) {
          final c = ByteData.sublistView(result).getUint32(i);
          expect(colors.palette, contains(0xff000000 | (c >> 8)));
        }
      }
      expect(DisplayProfile.values, isNot(contains(p)));
    }
  });
  testWidgets(
      'canvas, frame, layers and export follow a test size and method policy',
      (tester) async {
    const inks = [
      InkColor('white', 'W', 0xffffffff),
      InkColor('black', 'B', 0xff000000)
    ];
    final p = DisplayProfile.preview('fixture', DisplaySize(189, 123, 1),
        ColorProfile('test', inks, methods: [Dither.none]));
    final a = Artwork()..texts.add(Lettering('text'));
    a.switchPanel(p);
    expect(a.center, const Offset(94.5, 61.5));
    expect(a.texts.first.center, a.center);
    expect(a.method, Dither.none);
    expect(() => convertFrame(Uint8List(189 * 123 * 4), p, Dither.floyd),
        throwsArgumentError);
    await tester.runAsync(() async {
      final source = templateImage(0);
      final frame = compose(a, source);
      final raw = (await frame.toByteData())!.buffer.asUint8List();
      final result = await toImage(convertFrame(raw, p, a.method), p);
      expect([result.width, result.height], [189, 123]);
      source.dispose();
      frame.dispose();
      result.dispose();
    });
  });
  test('negotiation rejects unknown, mismatched, malformed and unsafe claims',
      () async {
    for (final p in DisplayProfile.values) {
      final transport = _FixtureTransport(p);
      final info = await negotiate(transport);
      expect(info.panel, same(p));
      expect(info.canPrint, false);
      expect(() => info.requirePrintable(p, 1), throwsStateError);
      final m =
          jsonDecode(utf8.decode(await transport.readCapabilities())) as Map;
      for (final change in [
        {'profile_id': 'c3'},
        {'profile_id': 'unknown'},
        {'protocol': 2},
        {'width': 1},
        {'height': 1},
        {'color_count': 0},
        {'color_id': 'unknown'},
        {'adapter_id': 'unknown'},
        {'encoding': '2bpp'},
        {'encoding_version': 1},
        {'max_chunk': 0},
        {'max_frame': 1},
        {'print': true}
      ]) {
        expect(
            () => DeviceCapabilities.parse(
                utf8.encode(jsonEncode({...m, ...change}))),
            throwsFormatException);
      }
    }
    expect(() => DeviceCapabilities.parse([255]), throwsFormatException);
    expect(
        () => DeviceCapabilities.parse(Uint8List(4097)), throwsFormatException);
  });
}

final class _FixtureTransport implements CapabilityTransport {
  final DisplayProfile panel;
  _FixtureTransport(this.panel);
  @override
  Future<List<int>> readCapabilities() async => utf8.encode(jsonEncode({
        'protocol': 1,
        'profile_id': panel.id,
        'width': panel.width,
        'height': panel.height,
        'color_id': panel.colors.id,
        'color_count': panel.palette.length,
        'encoding': panel.encoding?.format,
        'encoding_version': panel.encoding?.version,
        'adapter_id': panel.driver?.adapterId,
        'max_chunk': 180,
        'max_frame': panel.width * panel.height * 4,
        'print': false
      }));
}
