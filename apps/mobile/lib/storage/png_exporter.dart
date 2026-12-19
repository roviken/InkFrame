import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum PngExportStatus { saved, cancelled }

class PngExportResult {
  final PngExportStatus status;
  final String? location;

  const PngExportResult.saved({this.location}) : status = PngExportStatus.saved;

  const PngExportResult.cancelled()
      : status = PngExportStatus.cancelled,
        location = null;

  bool get isSaved => status == PngExportStatus.saved;
  bool get isCancelled => status == PngExportStatus.cancelled;
}

class PngExportException implements Exception {
  final String message;

  const PngExportException(this.message);

  @override
  String toString() => message;
}

typedef SaveLocationPicker = Future<FileSaveLocation?> Function({
  required String suggestedName,
  required List<XTypeGroup> acceptedTypeGroups,
});

typedef PngFileWriter = Future<void> Function(String path, Uint8List bytes);

String sanitizePngFileName(String rawName) {
  var cleaned = rawName.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
  cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');
  cleaned = cleaned.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  if (cleaned.isEmpty) {
    return 'inkframe_export.png';
  }
  final lower = cleaned.toLowerCase();
  if (lower == '.png' || lower == 'png') {
    return 'inkframe_export.png';
  }
  if (!lower.endsWith('.png')) {
    cleaned = '$cleaned.png';
  }
  return cleaned;
}

class PngExporter {
  static const String channelName = 'inkframe/export';
  static const MethodChannel defaultChannel = MethodChannel(channelName);

  final TargetPlatform? platform;
  final MethodChannel channel;
  final SaveLocationPicker? saveLocationPicker;
  final PngFileWriter? writeFile;

  const PngExporter({
    this.platform,
    this.channel = defaultChannel,
    this.saveLocationPicker,
    this.writeFile,
  });

  TargetPlatform get _effectivePlatform => platform ?? defaultTargetPlatform;

  Future<PngExportResult> exportPng({
    required Uint8List bytes,
    required String suggestedName,
  }) async {
    if (bytes.isEmpty) {
      throw const PngExportException('PNG 数据为空，无法导出');
    }

    final fileName = sanitizePngFileName(suggestedName);
    final targetPlatform = _effectivePlatform;

    if (targetPlatform == TargetPlatform.android ||
        targetPlatform == TargetPlatform.iOS) {
      return _exportViaNativeChannel(fileName: fileName, bytes: bytes);
    }

    return _exportViaSaveDialog(fileName: fileName, bytes: bytes);
  }

  Future<PngExportResult> _exportViaNativeChannel({
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final raw = await channel.invokeMethod<dynamic>(
        'savePng',
        <String, dynamic>{
          'fileName': fileName,
          'bytes': bytes,
        },
      );
      if (raw == null) {
        return const PngExportResult.cancelled();
      }
      if (raw is Map) {
        final status = raw['status'] as String?;
        if (status == 'cancelled') {
          return const PngExportResult.cancelled();
        }
        if (status == 'saved') {
          final path = raw['path'] as String?;
          final resolved = (path != null && path.trim().isNotEmpty)
              ? path.trim()
              : fileName;
          return PngExportResult.saved(location: resolved);
        }
        if (status == 'error') {
          final msg = raw['message'] as String?;
          throw PngExportException(
            (msg != null && msg.trim().isNotEmpty) ? msg.trim() : '保存 PNG 失败',
          );
        }
      }
      throw const PngExportException('导出返回结果异常');
    } on MissingPluginException {
      throw const PngExportException('当前平台暂不支持导出 PNG，请更新应用后重试');
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        return const PngExportResult.cancelled();
      }
      final msg = e.message?.trim();
      throw PngExportException(
        (msg != null && msg.isNotEmpty) ? msg : '保存 PNG 失败 (${e.code})',
      );
    }
  }

  Future<PngExportResult> _exportViaSaveDialog({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final picker = saveLocationPicker ?? _defaultSaveLocationPicker;
    final target = await picker(
      suggestedName: fileName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PNG', extensions: ['png']),
      ],
    );
    if (target == null) {
      return const PngExportResult.cancelled();
    }
    final writer = writeFile ?? _defaultWriteFile;
    await writer(target.path, bytes);
    return PngExportResult.saved(location: target.path);
  }

  static Future<FileSaveLocation?> _defaultSaveLocationPicker({
    required String suggestedName,
    required List<XTypeGroup> acceptedTypeGroups,
  }) {
    return getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: acceptedTypeGroups,
    );
  }

  static Future<void> _defaultWriteFile(String path, Uint8List bytes) async {
    final target = File(path);
    await target.parent.create(recursive: true);
    final tmp = File('$path.$pid.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
