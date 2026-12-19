import 'dart:convert';
import 'dart:typed_data';

import 'ecdsa_p256.dart';
import 'sha256.dart';
import 'zip_reader.dart';

class IfwValidationException implements Exception {
  final String message;
  const IfwValidationException(this.message);
  @override
  String toString() => 'IfwValidationException: $message';
}

final class IfwDisplaySpec {
  final int width;
  final int height;
  final String driver;
  final int colorCount;

  const IfwDisplaySpec({
    required this.width,
    required this.height,
    required this.driver,
    required this.colorCount,
  });
}

final class IfwManifest {
  final int formatVersion;
  final String product;
  final String model;
  final String hardwareRevision;
  final String mcu;
  final String firmwareVersion;
  final String minimumFirmwareVersion;
  final int protocolVersion;
  final IfwDisplaySpec display;
  final int firmwareSize;
  final String firmwareSha256;
  final String signatureAlgorithm;
  final String keyId;

  const IfwManifest({
    required this.formatVersion,
    required this.product,
    required this.model,
    required this.hardwareRevision,
    required this.mcu,
    required this.firmwareVersion,
    required this.minimumFirmwareVersion,
    required this.protocolVersion,
    required this.display,
    required this.firmwareSize,
    required this.firmwareSha256,
    required this.signatureAlgorithm,
    required this.keyId,
  });

  static final _semverRe =
      RegExp(r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z.-]+)?$');
  static final _shaRe = RegExp(r'^[0-9a-f]{64}$');

  factory IfwManifest.fromJson(Map<String, dynamic> m) {
    if (m['format'] != 'IFW' || m['format_version'] != 1) {
      throw const IfwValidationException('Unsupported IFW format/version');
    }
    if (m['product'] != 'InkFrame' || m['mcu'] != 'ESP32-C3') {
      throw const IfwValidationException('Incompatible product or MCU');
    }
    final model = m['model'];
    final hwRev = m['hardware_revision'];
    final fwVer = m['firmware_version'];
    final minVer = m['minimum_firmware_version'];
    final proto = m['protocol_version'];
    if (model is! String ||
        model.isEmpty ||
        hwRev is! String ||
        hwRev.isEmpty ||
        fwVer is! String ||
        !_semverRe.hasMatch(fwVer) ||
        minVer is! String ||
        !_semverRe.hasMatch(minVer) ||
        proto is! int ||
        proto < 1) {
      throw const IfwValidationException('Invalid manifest metadata fields');
    }

    final disp = m['display'];
    if (disp is! Map<String, dynamic> ||
        disp['width'] is! int ||
        disp['height'] is! int ||
        disp['color_count'] is! int ||
        disp['driver'] is! String ||
        (disp['driver'] as String).isEmpty) {
      throw const IfwValidationException('Invalid display spec in manifest');
    }

    final fw = m['firmware'];
    if (fw is! Map<String, dynamic> ||
        fw['file'] != 'firmware.bin' ||
        fw['size'] is! int ||
        (fw['size'] as int) <= 0 ||
        fw['sha256'] is! String ||
        !_shaRe.hasMatch(fw['sha256'] as String)) {
      throw const IfwValidationException('Invalid firmware spec in manifest');
    }

    final sec = m['security'];
    if (sec is! Map<String, dynamic> ||
        sec['signature_algorithm'] != 'ECDSA-P256-SHA256' ||
        sec['signature_file'] != 'firmware.sig' ||
        sec['key_id'] is! String ||
        (sec['key_id'] as String).isEmpty) {
      throw const IfwValidationException('Invalid security spec in manifest');
    }

    return IfwManifest(
      formatVersion: 1,
      product: 'InkFrame',
      model: model,
      hardwareRevision: hwRev,
      mcu: 'ESP32-C3',
      firmwareVersion: fwVer,
      minimumFirmwareVersion: minVer,
      protocolVersion: proto,
      display: IfwDisplaySpec(
        width: disp['width'] as int,
        height: disp['height'] as int,
        driver: disp['driver'] as String,
        colorCount: disp['color_count'] as int,
      ),
      firmwareSize: fw['size'] as int,
      firmwareSha256: fw['sha256'] as String,
      signatureAlgorithm: sec['signature_algorithm'] as String,
      keyId: sec['key_id'] as String,
    );
  }
}

final class IfwPackage {
  final IfwManifest manifest;
  final Uint8List firmwareBytes;
  final Uint8List signatureBytes;
  final String releaseNotes;

  const IfwPackage._({
    required this.manifest,
    required this.firmwareBytes,
    required this.signatureBytes,
    required this.releaseNotes,
  });

  /// Parse and validate an `.ifw` archive against device constraints and an
  /// optional public key verifier. When [verifier] is omitted, ZIP structure,
  /// manifest metadata, compatibility, size and SHA-256 are still enforced.
  static IfwPackage parseAndVerify(
    Uint8List ifwBytes, {
    EcdsaP256Verifier? verifier,
    String? expectedModel,
    String? expectedHardwareRevision,
    int? maxPartitionBytes,
    int? supportedProtocolVersion,
  }) {
    final Map<String, Uint8List> entries;
    try {
      entries = readZipEntries(ifwBytes);
    } on FormatException catch (e) {
      throw IfwValidationException(e.message);
    }

    for (final req in const [
      'manifest.json',
      'firmware.bin',
      'firmware.sig',
      'release-notes.md'
    ]) {
      if (!entries.containsKey(req)) {
        throw IfwValidationException('Missing required entry: $req');
      }
    }

    final Map<String, dynamic> rawManifest;
    try {
      final decoded = jsonDecode(utf8.decode(entries['manifest.json']!));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Manifest must be JSON object');
      }
      rawManifest = decoded;
    } on FormatException catch (e) {
      throw IfwValidationException('Invalid manifest JSON: ${e.message}');
    }

    final manifest = IfwManifest.fromJson(rawManifest);

    if (expectedModel != null && manifest.model != expectedModel) {
      throw IfwValidationException(
          'Model mismatch: expected $expectedModel, got ${manifest.model}');
    }
    if (expectedHardwareRevision != null &&
        manifest.hardwareRevision != expectedHardwareRevision) {
      throw IfwValidationException('Hardware revision mismatch');
    }
    if (supportedProtocolVersion != null &&
        manifest.protocolVersion > supportedProtocolVersion) {
      throw IfwValidationException('Unsupported OTA protocol version');
    }

    final fwBytes = entries['firmware.bin']!;
    if (fwBytes.length != manifest.firmwareSize) {
      throw const IfwValidationException('Firmware byte size mismatch');
    }
    if (maxPartitionBytes != null && fwBytes.length > maxPartitionBytes) {
      throw IfwValidationException(
          'Firmware (${fwBytes.length} B) exceeds partition capacity ($maxPartitionBytes B)');
    }

    final actualSha = sha256Hex(fwBytes);
    if (actualSha != manifest.firmwareSha256) {
      throw const IfwValidationException('Firmware SHA-256 mismatch');
    }

    final sigBytes = entries['firmware.sig']!;
    if (verifier != null &&
        (sigBytes.isEmpty || !verifier.verify(fwBytes, sigBytes))) {
      throw const IfwValidationException('Firmware signature verification failed');
    }

    return IfwPackage._(
      manifest: manifest,
      firmwareBytes: fwBytes,
      signatureBytes: sigBytes,
      releaseNotes: utf8.decode(entries['release-notes.md']!),
    );
  }
}
