import 'dart:io';
import 'dart:typed_data';

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/i18n/mobile_language.dart';
import 'package:inkframe_mobile/i18n/mobile_messages.dart';
import 'package:inkframe_mobile/main.dart';
import 'package:inkframe_mobile/models/artwork.dart';
import 'package:inkframe_mobile/storage/works_store.dart';

final _tinyPng = Uint8List.fromList([
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  13,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  248,
  207,
  192,
  240,
  31,
  0,
  5,
  0,
  1,
  255,
  137,
  153,
  61,
  29,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
]);

Future<void> _setSurface(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _setLocale(WidgetTester tester, Locale locale) async {
  tester.platformDispatcher.localeTestValue = locale;
  tester.platformDispatcher.localesTestValue = [locale];
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
}

Future<void> _pumpApp(
  WidgetTester tester, {
  WorksStore? store,
  Locale locale = const Locale('zh', 'CN'),
}) async {
  await _setSurface(tester);
  await _setLocale(tester, locale);
  await tester.pumpWidget(InkFrameMobileApp(persistent: false, store: store));
  await tester.pumpAndSettle();
}

Future<void> _openMine(WidgetTester tester) async {
  await tester.tap(find.text('我的').last);
  await tester.pumpAndSettle();
}

Future<void> _openLanguagePicker(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('language-picker')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('language picker lists follow-system, zh, en and ja',
      (tester) async {
    await _pumpApp(tester);
    await _openMine(tester);
    expect(find.byKey(const ValueKey('language-picker')), findsOneWidget);

    await _openLanguagePicker(tester);
    expect(find.text('跟随系统'), findsWidgets);
    expect(find.text('简体中文'), findsWidgets);
    expect(find.text('English'), findsWidgets);
    expect(find.text('日本語'), findsWidgets);
  });

  testWidgets('switching language updates the whole UI immediately',
      (tester) async {
    await _pumpApp(tester);
    expect(find.text('选择图片'), findsOneWidget);
    expect(find.text('首页'), findsWidgets);

    await _openMine(tester);
    await _openLanguagePicker(tester);
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    expect(find.text('Mine'), findsWidgets);
    expect(find.text('Language'), findsOneWidget);
    expect(find.textContaining('English'), findsWidgets);

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Choose image'), findsOneWidget);
    expect(find.text('选择图片'), findsNothing);

    await tester.tap(find.text('Mine').last);
    await tester.pumpAndSettle();
    await _openLanguagePicker(tester);
    await tester.tap(find.text('日本語').last);
    await tester.pumpAndSettle();
    expect(find.text('マイページ'), findsWidgets);
    expect(find.text('言語'), findsOneWidget);
  });

  testWidgets('error toasts follow the selected language', (tester) async {
    await _pumpApp(tester);
    await _openMine(tester);
    await _openLanguagePicker(tester);
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Four-color preview'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Send to InkFrame →'), 200);
    await tester.ensureVisible(find.text('Send to InkFrame →'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to InkFrame →'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Connect an InkFrame BLE device'), findsWidgets);
    expect(find.textContaining('请先在设备页连接'), findsNothing);
  });

  testWidgets('language switch keeps saved works and other settings',
      (tester) async {
    final store = WorksStore(inMemory: true);
    final art = MobileArtwork(id: 'keep_me', name: '用户作品标题');
    await store.saveWork(art, _tinyPng);
    await store.saveSettings(const MobileSettings(darkTheme: true));

    await _pumpApp(tester, store: store);
    expect(find.text('用户作品标题'), findsWidgets);

    await _openMine(tester);
    await _openLanguagePicker(tester);
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('用户作品标题'), findsWidgets);
    final settings = await store.loadSettings();
    expect(settings.darkTheme, isTrue);
    final works = await store.listWorks();
    expect(works, hasLength(1));
    expect(works.first.name, '用户作品标题');
  });

  testWidgets('restart remembers the selected language', (tester) async {
    final store = WorksStore(inMemory: true);

    await _pumpApp(tester, store: store);
    await _openMine(tester);
    await _openLanguagePicker(tester);
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await tester.pumpWidget(InkFrameMobileApp(persistent: false, store: store));
    await tester.pumpAndSettle();
    expect(find.text('Choose image'), findsOneWidget);
    expect(find.text('选择图片'), findsNothing);

    final settings = await store.loadSettings();
    expect(settings.language, 'en');
  });

  testWidgets('follow system updates when the platform locale changes',
      (tester) async {
    await _pumpApp(tester, locale: const Locale('zh', 'CN'));
    await _openMine(tester);
    await _openLanguagePicker(tester);
    await tester.tap(find.text('跟随系统').last);
    await tester.pumpAndSettle();
    expect(find.text('选择图片'), findsNothing);
    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    expect(find.text('选择图片'), findsOneWidget);

    tester.platformDispatcher.localeTestValue = const Locale('ja');
    tester.platformDispatcher.localesTestValue = const [Locale('ja')];
    tester.binding.handleLocaleChanged();
    await tester.pumpAndSettle();
    expect(find.text('画像を選ぶ'), findsOneWidget);
    expect(find.text('选择图片'), findsNothing);

    tester.platformDispatcher.localeTestValue = const Locale('en');
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    tester.binding.handleLocaleChanged();
    await tester.pumpAndSettle();
    expect(find.text('Choose image'), findsOneWidget);
    expect(find.text('画像を選ぶ'), findsNothing);
  });

  test('reopening the store remembers language and other settings', () async {
    final tmp = await Directory.systemTemp.createTemp('inkframe_i18n_disk_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    final store = WorksStore(rootDir: tmp);
    await store.saveSettings(const MobileSettings(
      darkTheme: true,
      lastDeviceId: 'dev-keep',
      language: 'ja',
    ));
    final reopened = WorksStore(rootDir: tmp);
    final settings = await reopened.loadSettings();
    expect(settings.language, 'ja');
    expect(settings.darkTheme, isTrue);
    expect(settings.lastDeviceId, 'dev-keep');
  });

  test('settings json roundtrip keeps language and other fields', () {
    const original = MobileSettings(
      autoConnect: false,
      lastDeviceId: 'dev-1',
      darkTheme: true,
      language: 'ja',
    );
    final restored = MobileSettings.fromJson(original.toJson());
    expect(restored.autoConnect, isFalse);
    expect(restored.lastDeviceId, 'dev-1');
    expect(restored.darkTheme, isTrue);
    expect(restored.language, 'ja');
  });

  test('language tags, system resolve and placeholder parity', () {
    expect(
        MobileLanguagePreference.parse(null), MobileLanguagePreference.system);
    expect(
        MobileLanguagePreference.parse('en'), MobileLanguagePreference.english);
    expect(
      MobileLanguage.resolve('system', const [Locale('ja', 'JP')]),
      MobileLanguage.japanese,
    );
    expect(
      MobileLanguage.resolve('system', const [Locale('zh', 'CN')]),
      MobileLanguage.simplified,
    );
    expect(
      MobileLanguage.resolve('en', const [Locale('zh', 'CN')]),
      MobileLanguage.english,
    );
    for (final row in mobileMessages.entries) {
      expect(row.value.length, 2, reason: row.key);
      for (final value in row.value) {
        expect(value, isNotEmpty, reason: row.key);
        for (final token in ['{0}', '{1}']) {
          expect(value.contains(token), row.key.contains(token),
              reason: row.key);
        }
      }
    }
  });

  test('controller language change does not drop in-memory works', () async {
    final store = WorksStore(inMemory: true);
    final ctrl = MobileStudioController(persistent: false, store: store);
    addTearDown(ctrl.dispose);
    await ctrl.initialize();
    await ctrl.saveCurrentWork(name: '保留作品');
    await ctrl.setDarkTheme(true);
    await ctrl.setLanguage('en');
    expect(ctrl.languagePreference, 'en');
    expect(ctrl.savedWorks.single.name, '保留作品');
    expect(ctrl.darkTheme, isTrue);
    expect(ctrl.t('选择图片'), 'Choose image');
  });
}
