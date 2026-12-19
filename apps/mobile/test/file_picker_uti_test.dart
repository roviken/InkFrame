import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/ble_controller.dart';
import 'package:inkframe_mobile/file_types.dart';
import 'package:inkframe_mobile/main.dart';
import 'package:inkframe_mobile/screens/device_ota_screen.dart';

class _MemoryXFile extends XFile {
  final Uint8List _bytes;
  final String _name;

  _MemoryXFile(this._bytes, this._name) : super('');

  @override
  String get name => _name;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Future<String> readAsString({dynamic encoding}) async =>
      String.fromCharCodes(_bytes);
}

class _FakeFileSelectorPlatform extends FileSelectorPlatform {
  List<XTypeGroup>? lastAcceptedTypeGroups;
  XFile? nextFile;
  Object? nextError;
  int callCount = 0;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    callCount++;
    lastAcceptedTypeGroups = acceptedTypeGroups;
    final err = nextError;
    if (err != null) throw err;
    return nextFile;
  }
}

/// Minimal parser for Apple XML property list 1.0 files used by `Info.plist`.
dynamic _parsePlistValue(String xml, _Cursor cursor) {
  cursor.skipWs();
  final tag = cursor.readTag();
  if (tag == null) {
    throw FormatException('Unexpected end of plist at ${cursor.pos}');
  }
  switch (tag.name) {
    case 'true':
      if (!tag.selfClosing) {
        throw FormatException('Expected self-closing <true/> at ${cursor.pos}');
      }
      return true;
    case 'false':
      if (!tag.selfClosing) {
        throw FormatException('Expected self-closing <false/> at ${cursor.pos}');
      }
      return false;
    case 'string':
      if (tag.selfClosing) return '';
      return _unescapeXml(cursor.readUntilClosingTag('string'));
    case 'integer':
      return int.parse(cursor.readUntilClosingTag('integer').trim());
    case 'array':
      if (tag.selfClosing) return <dynamic>[];
      final items = <dynamic>[];
      while (true) {
        cursor.skipWs();
        if (cursor.tryConsumeClosingTag('array')) break;
        items.add(_parsePlistValue(xml, cursor));
      }
      return items;
    case 'dict':
      if (tag.selfClosing) return <String, dynamic>{};
      final map = <String, dynamic>{};
      while (true) {
        cursor.skipWs();
        if (cursor.tryConsumeClosingTag('dict')) break;
        final keyTag = cursor.readTag();
        if (keyTag == null || keyTag.name != 'key' || keyTag.selfClosing) {
          throw FormatException('Expected <key> in <dict> at ${cursor.pos}');
        }
        final key = _unescapeXml(cursor.readUntilClosingTag('key'));
        map[key] = _parsePlistValue(xml, cursor);
      }
      return map;
    default:
      throw FormatException('Unsupported plist tag <${tag.name}>');
  }
}

Map<String, dynamic> _parsePlist(String xml) {
  final start = xml.indexOf('<plist');
  if (start < 0) throw const FormatException('Missing <plist> root element');
  final openEnd = xml.indexOf('>', start);
  if (openEnd < 0) throw const FormatException('Unterminated <plist> tag');
  final cursor = _Cursor(xml, openEnd + 1);
  final root = _parsePlistValue(xml, cursor);
  cursor.skipWs();
  if (!cursor.tryConsumeClosingTag('plist')) {
    throw const FormatException('Missing closing </plist> tag');
  }
  if (root is! Map<String, dynamic>) {
    throw const FormatException('Expected top-level <dict> in plist');
  }
  return root;
}

String _unescapeXml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

class _Tag {
  final String name;
  final bool selfClosing;
  const _Tag(this.name, {this.selfClosing = false});
}

class _Cursor {
  final String src;
  int pos;
  _Cursor(this.src, this.pos);

  void skipWs() {
    while (pos < src.length) {
      final ch = src.codeUnitAt(pos);
      if (ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D) {
        pos++;
      } else if (src.startsWith('<!--', pos)) {
        final end = src.indexOf('-->', pos + 4);
        if (end < 0) throw const FormatException('Unterminated XML comment');
        pos = end + 3;
      } else {
        break;
      }
    }
  }

  _Tag? readTag() {
    if (pos >= src.length || src[pos] != '<') return null;
    if (src.startsWith('</', pos)) return null;
    final end = src.indexOf('>', pos);
    if (end < 0) throw FormatException('Unterminated tag at $pos');
    var inner = src.substring(pos + 1, end).trim();
    final selfClosing = inner.endsWith('/');
    if (selfClosing) {
      inner = inner.substring(0, inner.length - 1).trim();
    }
    pos = end + 1;
    final name = inner.split(RegExp(r'\s+')).first;
    return _Tag(name, selfClosing: selfClosing);
  }

  String readUntilClosingTag(String name) {
    final closing = '</$name>';
    final end = src.indexOf(closing, pos);
    if (end < 0) throw FormatException('Missing closing $closing');
    final content = src.substring(pos, end);
    pos = end + closing.length;
    return content;
  }

  bool tryConsumeClosingTag(String name) {
    final closing = '</$name>';
    if (src.startsWith(closing, pos)) {
      pos += closing.length;
      return true;
    }
    return false;
  }
}

void main() {
  group('InkFrameFileTypes UTI configuration', () {
    test('defines exact UTIs and extensions without allowing arbitrary files', () {
      expect(InkFrameFileTypes.image.allowsAny, isFalse);
      expect(
        InkFrameFileTypes.image.extensions,
        orderedEquals(const ['png', 'jpg', 'jpeg', 'webp']),
      );
      expect(
        InkFrameFileTypes.image.mimeTypes,
        orderedEquals(const ['image/png', 'image/jpeg', 'image/webp']),
      );
      expect(
        InkFrameFileTypes.image.uniformTypeIdentifiers,
        orderedEquals(const [
          'public.png',
          'public.jpeg',
          'org.webmproject.webp',
        ]),
      );

      expect(InkFrameFileTypes.ifwPackage.allowsAny, isFalse);
      expect(
        InkFrameFileTypes.ifwPackage.extensions,
        orderedEquals(const ['ifw']),
      );
      expect(
        InkFrameFileTypes.ifwPackage.uniformTypeIdentifiers,
        orderedEquals(const [InkFrameFileTypes.ifwUti]),
      );
      expect(
        InkFrameFileTypes.ifwPackage.uniformTypeIdentifiers,
        isNot(contains('public.zip-archive')),
      );
      expect(
        InkFrameFileTypes.ifwPackage.uniformTypeIdentifiers,
        isNot(contains('public.data')),
      );

      expect(InkFrameFileTypes.pemPublicKey.allowsAny, isFalse);
      expect(
        InkFrameFileTypes.pemPublicKey.extensions,
        orderedEquals(const ['pem']),
      );
      expect(
        InkFrameFileTypes.pemPublicKey.uniformTypeIdentifiers,
        orderedEquals(const [InkFrameFileTypes.pemUti]),
      );
      expect(
        InkFrameFileTypes.pemPublicKey.uniformTypeIdentifiers,
        isNot(contains('public.plain-text')),
      );
      expect(
        InkFrameFileTypes.pemPublicKey.uniformTypeIdentifiers,
        isNot(contains('public.data')),
      );
    });

    test('iOS Info.plist declares custom UTIs for .ifw and .pem', () {
      final plistFile = File('ios/Runner/Info.plist');
      expect(plistFile.existsSync(), isTrue);

      final plist = _parsePlist(plistFile.readAsStringSync());

      final exported =
          (plist['UTExportedTypeDeclarations'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>();
      expect(exported, isNotNull);
      final ifwDecl = exported!.firstWhere(
        (d) => d['UTTypeIdentifier'] == InkFrameFileTypes.ifwUti,
        orElse: () => <String, dynamic>{},
      );
      expect(ifwDecl['UTTypeIdentifier'], InkFrameFileTypes.ifwUti);
      expect(ifwDecl['UTTypeDescription'], 'InkFrame Firmware Package');
      expect(
        ifwDecl['UTTypeConformsTo'],
        containsAll(const ['public.zip-archive', 'public.data']),
      );
      final ifwTags = ifwDecl['UTTypeTagSpecification'] as Map<String, dynamic>;
      expect(
        ifwTags['public.filename-extension'],
        orderedEquals(const ['ifw']),
      );

      final imported =
          (plist['UTImportedTypeDeclarations'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>();
      expect(imported, isNotNull);
      final pemDecl = imported!.firstWhere(
        (d) => d['UTTypeIdentifier'] == InkFrameFileTypes.pemUti,
        orElse: () => <String, dynamic>{},
      );
      expect(pemDecl['UTTypeIdentifier'], InkFrameFileTypes.pemUti);
      expect(pemDecl['UTTypeDescription'], 'PEM Public Key');
      expect(
        pemDecl['UTTypeConformsTo'],
        containsAll(const ['public.plain-text', 'public.data']),
      );
      final pemTags = pemDecl['UTTypeTagSpecification'] as Map<String, dynamic>;
      expect(
        pemTags['public.filename-extension'],
        orderedEquals(const ['pem']),
      );
      expect(
        pemTags['public.mime-type'],
        orderedEquals(const ['application/x-pem-file']),
      );
    });
  });

  group('Picker calls and cancel/error paths', () {
    late FileSelectorPlatform originalPlatform;
    late _FakeFileSelectorPlatform fakePlatform;

    setUp(() {
      originalPlatform = FileSelectorPlatform.instance;
      fakePlatform = _FakeFileSelectorPlatform();
      FileSelectorPlatform.instance = fakePlatform;
    });

    tearDown(() {
      FileSelectorPlatform.instance = originalPlatform;
    });

    testWidgets('image picker passes UTIs and handles cancel without navigating',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      fakePlatform.nextFile = null;

      await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
      await tester.tap(find.text('选择图片'));
      await tester.pumpAndSettle();

      expect(fakePlatform.callCount, 1);
      final groups = fakePlatform.lastAcceptedTypeGroups!;
      expect(groups, hasLength(1));
      expect(
        groups.single.uniformTypeIdentifiers,
        orderedEquals(const [
          'public.png',
          'public.jpeg',
          'org.webmproject.webp',
        ]),
      );
      expect(
        groups.single.extensions,
        orderedEquals(const ['png', 'jpg', 'jpeg', 'webp']),
      );
      // Cancel keeps user on Home and shows no error snackbar.
      expect(find.text('选择图片'), findsOneWidget);
      expect(find.text('图片编辑'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('image picker surfaces error via toast without crashing',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      fakePlatform.nextError = StateError('picker unavailable');

      await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
      await tester.tap(find.text('选择图片'));
      await tester.pumpAndSettle();

      expect(find.text('选择图片'), findsOneWidget);
      expect(find.text('图片编辑'), findsNothing);
      expect(find.textContaining('选择图片失败'), findsOneWidget);
    });

    testWidgets('OTA pickers pass UTIs, preserve state on cancel, and load files',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final ctrl = MobileStudioController(persistent: false);
      ctrl.onSystemLocalesChanged(const [Locale('zh', 'CN')]);
      addTearDown(ctrl.dispose);

      final initialIfw = Uint8List.fromList([1, 2, 3, 4]);
      ctrl.setIfwPackage(initialIfw, 'existing.ifw');
      ctrl.setPublicKey('-----BEGIN PUBLIC KEY-----\nEXISTING\n-----END PUBLIC KEY-----');
      ctrl.otaProgress = 0.5;
      ctrl.otaStatus = 'ready';

      final toasts = <String>[];

      await tester.pumpWidget(MaterialApp(
        home: OtaScreen(ctrl: ctrl, onToast: toasts.add),
      ));

      // Cancel IFW picker: state preserved, no toast.
      fakePlatform.nextFile = null;
      await tester.tap(find.text('升级包 (.ifw)'));
      await tester.pumpAndSettle();

      expect(
        fakePlatform.lastAcceptedTypeGroups!.single.uniformTypeIdentifiers,
        orderedEquals(const [InkFrameFileTypes.ifwUti]),
      );
      expect(ctrl.ifwFileName, 'existing.ifw');
      expect(ctrl.ifwBytes, initialIfw);
      expect(ctrl.otaProgress, 0.5);
      expect(ctrl.otaStatus, 'ready');
      expect(toasts, isEmpty);

      // Cancel PEM picker: state preserved, no toast.
      fakePlatform.nextFile = null;
      await tester.tap(find.text('验签公钥 (.pem)'));
      await tester.pumpAndSettle();

      expect(
        fakePlatform.lastAcceptedTypeGroups!.single.uniformTypeIdentifiers,
        orderedEquals(const [InkFrameFileTypes.pemUti]),
      );
      expect(ctrl.publicKeyPem, contains('EXISTING'));
      expect(toasts, isEmpty);

      // Select valid IFW file.
      final newIfw = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x00]);
      fakePlatform.nextFile = _MemoryXFile(newIfw, 'InkFrame-C4-v1.2.0.ifw');
      await tester.tap(find.text('升级包 (.ifw)'));
      await tester.pumpAndSettle();

      expect(ctrl.ifwFileName, 'InkFrame-C4-v1.2.0.ifw');
      expect(ctrl.ifwBytes, newIfw);
      expect(ctrl.otaProgress, 0);
      expect(ctrl.otaStatus, '');

      // Select valid PEM file.
      const newPem = '-----BEGIN PUBLIC KEY-----\nNEWKEY\n-----END PUBLIC KEY-----';
      fakePlatform.nextFile = _MemoryXFile(
        Uint8List.fromList(newPem.codeUnits),
        'release.pem',
      );
      await tester.tap(find.text('验签公钥 (.pem)'));
      await tester.pumpAndSettle();

      expect(ctrl.publicKeyPem, newPem);
      expect(toasts, isEmpty);

      // Error path surfaces toast and preserves existing state.
      fakePlatform.nextFile = null;
      fakePlatform.nextError = StateError('boom');
      await tester.tap(find.text('升级包 (.ifw)'));
      await tester.pumpAndSettle();
      expect(ctrl.ifwBytes, newIfw);
      expect(toasts.last, contains('选择固件包失败'));

      await tester.tap(find.text('验签公钥 (.pem)'));
      await tester.pumpAndSettle();
      expect(ctrl.publicKeyPem, newPem);
      expect(toasts.last, contains('选择公钥失败'));
    });
  });
}
