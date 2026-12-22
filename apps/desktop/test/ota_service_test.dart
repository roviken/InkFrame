import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/ota/ota_downloader.dart';
import 'package:inkframe_studio/ota/ota_service.dart';
import 'package:ota_package/ota_package.dart';

class _MockFetcher implements HttpBytesFetcher {
  final Uint8List ifwBytes;
  Uri? lastTextUri;
  _MockFetcher(this.ifwBytes);

  @override
  Future<String> getText(Uri uri) async {
    lastTextUri = uri;
    return jsonEncode({
      'tag_name': 'v1.2.0',
      'body': 'Online OTA release',
      'assets': [
        {
          'name': 'InkFrame-C4-v1.2.0.ifw',
          'browser_download_url':
              'https://github.com/roviken/InkFrame/releases/download/v1.2.0/InkFrame-C4-v1.2.0.ifw',
        }
      ]
    });
  }

  @override
  Future<Uint8List> getBytes(
      Uri uri, void Function(int received, int total)? onProgress) async {
    onProgress?.call(ifwBytes.length, ifwBytes.length);
    return ifwBytes;
  }
}

void main() {
  late Directory tempDir;
  late File pubKeyFile;
  late Uint8List ifwBytes;
  late Uint8List fwBytes;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('inkframe_ota_svc_test_');
    final privKey = File('${tempDir.path}/priv.pem');
    pubKeyFile = File('${tempDir.path}/pub.pem');
    fwBytes = Uint8List.fromList(List.generate(1536, (i) => (i * 3) & 0xff));
    final fwBin = File('${tempDir.path}/firmware.bin')..writeAsBytesSync(fwBytes);
    final notes = File('${tempDir.path}/release-notes.md')
      ..writeAsStringSync('# v1.2.0\n- Online OTA\n');
    final manifest = File('${tempDir.path}/manifest.json');
    final ifwFile = File('${tempDir.path}/InkFrame-C4-v1.2.0.ifw');

    Process.runSync('openssl', [
      'ecparam',
      '-name',
      'prime256v1',
      '-genkey',
      '-noout',
      '-out',
      privKey.path,
    ]);
    Process.runSync('openssl', [
      'ec',
      '-in',
      privKey.path,
      '-pubout',
      '-out',
      pubKeyFile.path,
    ]);
    Process.runSync('python', [
      '../../tools/firmware-packager/generate_manifest.py',
      '--firmware',
      fwBin.path,
      '--output',
      manifest.path,
      '--version',
      '1.2.0',
    ]);
    Process.runSync('python', [
      '../../tools/firmware-packager/build_package.py',
      '--firmware',
      fwBin.path,
      '--manifest',
      manifest.path,
      '--notes',
      notes.path,
      '--sign-key',
      privKey.path,
      '--output',
      ifwFile.path,
    ]);
    ifwBytes = ifwFile.readAsBytesSync();
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('checks online release, downloads IFW, verifies and transfers via BLE',
      () async {
    final verifier = EcdsaP256Verifier.fromPem(pubKeyFile.readAsStringSync());
    final fetcher = _MockFetcher(ifwBytes);
    final service = OtaService(
      verifier: verifier,
      downloader: OtaDownloader(fetcher: fetcher),
    );

    final release = await service.checkOnlineUpdate(model: 'C4');
    expect(
      fetcher.lastTextUri,
      Uri.parse('https://api.github.com/repos/roviken/InkFrame/releases/latest'),
    );
    expect(release, isNotNull);
    expect(release!.version, '1.2.0');

    final sim = SimulatedOtaTransport(deviceModel: 'C4');
    final transport = BleOtaTransport(sim);
    final stages = <OtaStage>[];

    final manifest = await service.upgradeFromOnlineRelease(
      release: release,
      transport: transport,
      onState: (s) => stages.add(s.stage),
    );

    expect(manifest.firmwareVersion, '1.2.0');
    expect(sim.writtenBytes, fwBytes);
    expect(stages, contains(OtaStage.downloading));
    expect(stages, contains(OtaStage.validating));
    expect(stages, contains(OtaStage.transferring));
    expect(stages, contains(OtaStage.verifyingDevice));
    expect(stages.last, OtaStage.completed);
  });
}
