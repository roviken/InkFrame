import 'dart:io';
import 'package:inkframe_studio/library.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/languages.dart';
import 'package:inkframe_studio/main.dart';

void main() {
  testWidgets('persists the selected locale in local settings', (tester) async {
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    state.update(() => state.page = 5);
    await tester.pump();
    final picker = tester.widget<DropdownButton<int>>(find.descendant(
        of: find.byKey(const ValueKey('language-picker')),
        matching: find.byType(DropdownButton<int>)));
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('inkframe-locale');
      try {
        final db = Library(folder);
        state.library = db;
        state.autoSave = false;
        picker.onChanged!(StudioLanguage.traditional.index);
        await db.pending;
        final prefs = await db.read('settings');
        expect(prefs['locale'], 'zh-Hant');
        expect(
            StudioLanguage.parse(prefs['locale']), StudioLanguage.traditional);
        expect(prefs['auto'], false);
      } finally {
        state.library = null;
        await folder.delete(recursive: true);
      }
    });
    await tester.pumpWidget(const SizedBox());
  });
  test('language tags, fallback and placeholder parity', () {
    expect(StudioLanguage.parse(null), StudioLanguage.simplified);
    expect(StudioLanguage.parse('xx'), StudioLanguage.simplified);
    for (final lang in StudioLanguage.values) {
      expect(StudioLanguage.parse(lang.locale.toLanguageTag()), lang);
    }
    for (final row in messages.entries) {
      expect(row.value.length, StudioLanguage.values.length - 1);
      for (final value in row.value) {
        expect(value, isNotEmpty);
        for (final token in ['{0}', '{1}']) {
          expect(value.contains(token), row.key.contains(token),
              reason: row.key);
        }
      }
    }
    final literal = RegExp(r"""tr\(['"]([^'"]+)['"]""");
    for (final file in Directory('lib')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      for (final match in literal.allMatches(file.readAsStringSync())) {
        expect(messages.containsKey(match[1]), isTrue, reason: match[1]);
      }
    }
  });
  testWidgets('switch all languages without losing the open artwork',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    await tester.pump();
    final dynamic state = tester.state(find.byType(Studio));
    state.art.name = '设置';
    final art = state.art;
    for (final lang in [
      ...StudioLanguage.values.skip(1),
      StudioLanguage.simplified
    ]) {
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('language-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(lang.nativeName).last);
      await tester.pumpAndSettle();
      expect(find.text(lang.text('界面语言')), findsOneWidget);
      expect(Localizations.localeOf(tester.element(find.byType(Studio))),
          lang.locale);
      expect(state.art, same(art));
      expect(state.art.name, '设置');
      for (final width in [600, 1024, 1440]) {
        tester.view.physicalSize = Size(width.toDouble(), 1000);
        for (final i in [0, 1, 2, 3, 4, 5]) {
          state.update(() => state.page = i);
          await tester.pump();
          expect(tester.takeException(), isNull,
              reason: '$lang $width page $i');
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
