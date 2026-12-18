import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ota_package/ota_package.dart';

void main() {
  late Directory tempDir;
  late File pubKeyFile;
  late File ifwFile;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('inkframe_ifw_test_');
    final privKey = File('${tempDir.path}/priv.pem');
    pubKeyFile = File('${tempDir.path}/pub.pem');
    final fwBin = File('${tempDir.path}/firmware.bin')
      ..writeAsBytesSync(List<int>.generate(2048, (i) => i & 0xff));
    final notes = File('${tempDir.path}/release-notes.md')
      ..writeAsStringSync('# v1.1.0\n- Initial OTA\n');
    final manifest = File('${tempDir.path}/manifest.json');
    ifwFile = File('${tempDir.path}/InkFrame-C4-v1.1.0.ifw');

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

    final genRes = Process.runSync('python', [
      '../../tools/firmware-packager/generate_manifest.py',
      '--firmware',
      fwBin.path,
      '--output',
      manifest.path,
      '--version',
      '1.1.0',
    ]);
    if (genRes.exitCode != 0) {
      fail('generate_manifest.py failed: ${genRes.stderr}');
    }

    final buildRes = Process.runSync('python', [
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
    if (buildRes.exitCode != 0) {
      fail('build_package.py failed: ${buildRes.stderr}');
    }
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('parses and verifies valid IFW package with ECDSA P-256', () {
    final verifier = EcdsaP256Verifier.fromPem(pubKeyFile.readAsStringSync());
    final pkg = IfwPackage.parseAndVerify(
      ifwFile.readAsBytesSync(),
      verifier: verifier,
      expectedModel: 'C4',
      expectedHardwareRevision: '1.0',
      maxPartitionBytes: 1728 * 1024,
      supportedProtocolVersion: 1,
    );

    expect(pkg.manifest.model, 'C4');
    expect(pkg.manifest.firmwareVersion, '1.1.0');
    expect(pkg.firmwareBytes.length, 2048);
    expect(pkg.releaseNotes, contains('Initial OTA'));
  });

  test('rejects incompatible model', () {
    final verifier = EcdsaP256Verifier.fromPem(pubKeyFile.readAsStringSync());
    expect(
      () => IfwPackage.parseAndVerify(
        ifwFile.readAsBytesSync(),
        verifier: verifier,
        expectedModel: 'C3',
      ),
      throwsA(isA<IfwValidationException>()),
    );
  });

  test('rejects firmware exceeding partition size', () {
    final verifier = EcdsaP256Verifier.fromPem(pubKeyFile.readAsStringSync());
    expect(
      () => IfwPackage.parseAndVerify(
        ifwFile.readAsBytesSync(),
        verifier: verifier,
        maxPartitionBytes: 1024,
      ),
      throwsA(isA<IfwValidationException>()),
    );
  });

  test('rejects corrupted archive bytes', () {
    final verifier = EcdsaP256Verifier.fromPem(pubKeyFile.readAsStringSync());
    final bad = Uint8List.fromList([1, 2, 3, 4, 5]);
    expect(
      () => IfwPackage.parseAndVerify(bad, verifier: verifier),
      throwsA(isA<IfwValidationException>()),
    );
  });
}
