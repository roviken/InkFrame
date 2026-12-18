import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/main.dart';
import 'package:inkframe_studio/languages.dart';
import 'package:inkframe_studio/artwork.dart';

void main() {
  testWidgets('capture studio', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 1200);
    await tester.runAsync(() async {
      for (final entry in {
        'Roboto': 'C:/Windows/Fonts/segoeui.ttf',
        'Arial': 'C:/Windows/Fonts/arial.ttf',
        'Microsoft YaHei': 'C:/Windows/Fonts/msyh.ttc',
        'MaterialIcons':
            '${Platform.environment["FLUTTER_ROOT"]}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
      }.entries) {
        await (FontLoader(entry.key)
              ..addFont(
                  File(entry.value).readAsBytes().then(ByteData.sublistView)))
            .load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
        key: key, child: const InkFrameStudio(persistent: false)));
    final dynamic state = tester.state(find.byType(Studio));
    state.setLanguage(StudioLanguage.english);
    await tester.pump();
    expect(find.text('Canvas'), findsOneWidget);
    final Artwork art = state.art;
    art
      ..template = 0
      ..name = 'Forest cabin';
    state.original.dispose();
    state.original = templateImage(0);
    final title = Lettering('FOREST',
        center: const Offset(116, 51), size: 36, color: 0xfffaf7e8);
    title.font = fontFamilies.indexOf("Arial");
    art.texts.add(title);
    state.selected = title;
    art.scaleAt(const Size(400, 300), 1.25, const Offset(215, 140));
    await tester.runAsync(() async {
      state.render(dirty: false);
      for (int i = 0; i < 100 && !state.ready; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      expect(state.ready, true);
    });
    await tester.pump();
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final pic = await boundary.toImage();
      final bytes = await pic.toByteData(format: ui.ImageByteFormat.png);
      await File('../../docs/studio.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
  });
}
