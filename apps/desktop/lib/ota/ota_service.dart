import 'dart:typed_data';

import 'package:ble_protocol/ble_protocol.dart';
import 'package:ota_package/ota_package.dart';

import 'ota_downloader.dart';

enum OtaStage {
  idle,
  checkingUpdate,
  downloading,
  validating,
  connecting,
  transferring,
  verifyingDevice,
  rebooting,
  completed,
  failed,
}

final class OtaProgressState {
  final OtaStage stage;
  final double progress;
  final String message;
  final IfwManifest? manifest;
  final String? error;

  const OtaProgressState({
    this.stage = OtaStage.idle,
    this.progress = 0,
    this.message = '',
    this.manifest,
    this.error,
  });
}

class OtaService {
  final EcdsaP256Verifier? verifier;
  final OtaDownloader downloader;

  OtaService({
    this.verifier,
    OtaDownloader? downloader,
  }) : downloader = downloader ?? OtaDownloader();

  Future<GitHubReleaseInfo?> checkOnlineUpdate({String model = 'C4'}) {
    return downloader.fetchLatestRelease(model: model);
  }

  Future<IfwManifest> upgradeFromOnlineRelease({
    required GitHubReleaseInfo release,
    required BleOtaTransport transport,
    String expectedModel = 'C4',
    String expectedHardwareRevision = '1.0',
    int maxPartitionBytes = 1728 * 1024,
    int supportedProtocolVersion = 1,
    required void Function(OtaProgressState state) onState,
  }) async {
    onState(OtaProgressState(
      stage: OtaStage.downloading,
      progress: 0.05,
      message: 'Downloading ${release.assetName}...',
    ));

    final bytes = await downloader.downloadIfw(
      release,
      onProgress: (rx, total) {
        final pct = total > 0 ? (rx / total).clamp(0.0, 1.0) : 0.0;
        onState(OtaProgressState(
          stage: OtaStage.downloading,
          progress: pct * 0.25,
          message: 'Downloading ${release.assetName} (${(pct * 100).round()}%)',
        ));
      },
    );

    return upgradeFromLocalIfw(
      ifwBytes: bytes,
      transport: transport,
      expectedModel: expectedModel,
      expectedHardwareRevision: expectedHardwareRevision,
      maxPartitionBytes: maxPartitionBytes,
      supportedProtocolVersion: supportedProtocolVersion,
      onState: onState,
    );
  }

  Future<IfwManifest> upgradeFromLocalIfw({
    required Uint8List ifwBytes,
    required BleOtaTransport transport,
    String expectedModel = 'C4',
    String expectedHardwareRevision = '1.0',
    int maxPartitionBytes = 1728 * 1024,
    int supportedProtocolVersion = 1,
    required void Function(OtaProgressState state) onState,
  }) async {
    try {
      onState(OtaProgressState(
        stage: OtaStage.validating,
        progress: 0.25,
        message: verifier != null
            ? 'Validating IFW manifest, SHA-256 and signature...'
            : 'Validating IFW manifest and SHA-256...',
      ));

      final pkg = IfwPackage.parseAndVerify(
        ifwBytes,
        verifier: verifier,
        expectedModel: expectedModel,
        expectedHardwareRevision: expectedHardwareRevision,
        maxPartitionBytes: maxPartitionBytes,
        supportedProtocolVersion: supportedProtocolVersion,
      );

      onState(OtaProgressState(
        stage: OtaStage.connecting,
        progress: 0.30,
        message: 'Initializing BLE OTA session...',
        manifest: pkg.manifest,
      ));

      final shaBytes = sha256Bytes(pkg.firmwareBytes);
      final sessionId =
          DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
      final session = await transport.begin(
        sessionId: sessionId,
        totalSize: pkg.firmwareBytes.length,
        sha256Bytes: shaBytes,
        model: pkg.manifest.model,
        signatureBytes: pkg.signatureBytes,
      );

      await transport.transferFirmware(
        firmwareBytes: pkg.firmwareBytes,
        session: session,
        onProgress: (sent, total) {
          final frac = total > 0 ? sent / total : 1.0;
          onState(OtaProgressState(
            stage: OtaStage.transferring,
            progress: 0.30 + frac * 0.55,
            message: 'Transferring firmware ($sent / $total B)...',
            manifest: pkg.manifest,
          ));
        },
      );

      onState(OtaProgressState(
        stage: OtaStage.verifyingDevice,
        progress: 0.90,
        message: 'Verifying firmware on ESP32-C3...',
        manifest: pkg.manifest,
      ));

      await transport.verifyAndCommit();

      onState(OtaProgressState(
        stage: OtaStage.rebooting,
        progress: 0.95,
        message: 'Switching boot partition and rebooting...',
        manifest: pkg.manifest,
      ));

      onState(OtaProgressState(
        stage: OtaStage.completed,
        progress: 1.0,
        message: 'Upgrade to v${pkg.manifest.firmwareVersion} complete',
        manifest: pkg.manifest,
      ));
      return pkg.manifest;
    } catch (e) {
      onState(OtaProgressState(
        stage: OtaStage.failed,
        progress: 0,
        message: 'OTA failed',
        error: e.toString(),
      ));
      rethrow;
    }
  }
}
