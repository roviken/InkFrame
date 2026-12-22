import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/ota/ota_downloader.dart';

class _RecordingFetcher implements HttpBytesFetcher {
  Uri? requestedUri;

  @override
  Future<String> getText(Uri uri) async {
    requestedUri = uri;
    return jsonEncode({
      'tag_name': 'v1.0.0',
      'body': 'Release notes',
      'assets': [
        {
          'name': 'InkFrame-C4-v1.0.0.ifw',
          'browser_download_url':
              'https://github.com/roviken/InkFrame/releases/download/v1.0.0/InkFrame-C4-v1.0.0.ifw',
        }
      ],
    });
  }

  @override
  Future<Uint8List> getBytes(
      Uri uri, void Function(int received, int total)? onProgress) async {
    return Uint8List(0);
  }
}

File _resolveDesktopFile(String relativePath) {
  final direct = File(relativePath);
  if (direct.existsSync()) return direct;
  final fromRepoRoot = File('apps/desktop/$relativePath');
  if (fromRepoRoot.existsSync()) return fromRepoRoot;
  fail('Could not locate $relativePath from ${Directory.current.path}');
}

/// Parses a flat Apple XML plist `<dict>` and validates structure and balance.
Map<String, Object> _parseFlatPlistDict(File file) {
  final raw = file.readAsStringSync();
  expect(raw, contains('<?xml version="1.0" encoding="UTF-8"?>'));
  expect(raw, contains('<plist version="1.0">'));
  expect(raw, contains('</plist>'));

  final dictMatch =
      RegExp(r'<dict>\s*([\s\S]*?)\s*</dict>').firstMatch(raw);
  expect(dictMatch, isNotNull, reason: '${file.path} missing <dict> block');

  final body = dictMatch!.group(1)!;
  final tokenPattern = RegExp(
    r'<key>([^<]+)</key>|<string>([^<]*)</string>|<(true|false)\s*/>',
  );
  final matches = tokenPattern.allMatches(body).toList();

  // Ensure there is no unparsed stray content inside <dict> besides whitespace.
  final stripped = body.replaceAll(tokenPattern, '').trim();
  expect(
    stripped,
    isEmpty,
    reason: '${file.path} contains unexpected XML tokens inside <dict>: $stripped',
  );
  expect(matches.length.isEven, isTrue,
      reason: '${file.path} has unmatched <key>/value pairs');

  final result = <String, Object>{};
  for (var i = 0; i < matches.length; i += 2) {
    final key = matches[i].group(1);
    expect(key, isNotNull, reason: '${file.path} expected <key> at pair $i');
    expect(result.containsKey(key), isFalse,
        reason: '${file.path} has duplicate key: $key');

    final valMatch = matches[i + 1];
    if (valMatch.group(2) != null) {
      result[key!] = valMatch.group(2)!;
    } else if (valMatch.group(3) != null) {
      result[key!] = valMatch.group(3) == 'true';
    } else {
      fail('${file.path} expected <string> or <true/>/<false/> for key $key');
    }
  }
  return result;
}

void main() {
  test('OtaDownloader defaults to roviken/InkFrame GitHub releases endpoint',
      () async {
    final fetcher = _RecordingFetcher();
    final downloader = OtaDownloader(fetcher: fetcher);

    expect(downloader.owner, 'roviken');
    expect(downloader.repo, 'InkFrame');

    final release = await downloader.fetchLatestRelease(model: 'C4');
    expect(
      fetcher.requestedUri,
      Uri.parse('https://api.github.com/repos/roviken/InkFrame/releases/latest'),
    );
    expect(release, isNotNull);
    expect(release!.tagName, 'v1.0.0');
  });

  test('macOS Info.plist is valid plist with NSBluetoothAlwaysUsageDescription',
      () {
    final infoPlist = _resolveDesktopFile('macos/Runner/Info.plist');
    final dict = _parseFlatPlistDict(infoPlist);

    final desc = dict['NSBluetoothAlwaysUsageDescription'];
    expect(desc, isA<String>());
    expect((desc as String).trim(), isNotEmpty);
  });

  test(
      'macOS Release.entitlements enables sandbox, bluetooth, and network client',
      () {
    final entitlements =
        _resolveDesktopFile('macos/Runner/Release.entitlements');
    final dict = _parseFlatPlistDict(entitlements);

    expect(dict['com.apple.security.app-sandbox'], isTrue);
    expect(dict['com.apple.security.device.bluetooth'], isTrue);
    expect(dict['com.apple.security.network.client'], isTrue);
    expect(dict['com.apple.security.files.user-selected.read-write'], isTrue);
  });

  test(
      'macOS DebugProfile.entitlements enables sandbox, bluetooth, and network client',
      () {
    final entitlements =
        _resolveDesktopFile('macos/Runner/DebugProfile.entitlements');
    final dict = _parseFlatPlistDict(entitlements);

    expect(dict['com.apple.security.app-sandbox'], isTrue);
    expect(dict['com.apple.security.cs.allow-jit'], isTrue);
    expect(dict['com.apple.security.device.bluetooth'], isTrue);
    expect(dict['com.apple.security.network.client'], isTrue);
    expect(dict['com.apple.security.network.server'], isTrue);
    expect(dict['com.apple.security.files.user-selected.read-write'], isTrue);
  });
}
