import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/artwork.dart';

class SavedWorkEntry {
  final String id;
  final String name;
  final String profileId;
  final bool starred;
  final DateTime updatedAt;
  final Uint8List? previewPng;

  const SavedWorkEntry({
    required this.id,
    required this.name,
    required this.profileId,
    required this.starred,
    required this.updatedAt,
    this.previewPng,
  });

  SavedWorkEntry copyWith({
    String? name,
    bool? starred,
    DateTime? updatedAt,
    Uint8List? previewPng,
  }) =>
      SavedWorkEntry(
        id: id,
        name: name ?? this.name,
        profileId: profileId,
        starred: starred ?? this.starred,
        updatedAt: updatedAt ?? this.updatedAt,
        previewPng: previewPng ?? this.previewPng,
      );
}

class MobileSettings {
  final bool autoConnect;
  final String? lastDeviceId;
  final bool darkTheme;
  final String language;

  const MobileSettings({
    this.autoConnect = true,
    this.lastDeviceId,
    this.darkTheme = false,
    this.language = 'system',
  });

  MobileSettings copyWith({
    bool? autoConnect,
    String? lastDeviceId,
    bool clearLastDevice = false,
    bool? darkTheme,
    String? language,
  }) =>
      MobileSettings(
        autoConnect: autoConnect ?? this.autoConnect,
        lastDeviceId:
            clearLastDevice ? null : (lastDeviceId ?? this.lastDeviceId),
        darkTheme: darkTheme ?? this.darkTheme,
        language: language ?? this.language,
      );

  Map<String, dynamic> toJson() => {
        'autoConnect': autoConnect,
        'lastDeviceId': lastDeviceId,
        'darkTheme': darkTheme,
        'language': language,
      };

  factory MobileSettings.fromJson(Map<String, dynamic> json) => MobileSettings(
        autoConnect: json['autoConnect'] as bool? ?? true,
        lastDeviceId: json['lastDeviceId'] as String?,
        darkTheme: json['darkTheme'] as bool? ?? false,
        language: json['language'] as String? ?? 'system',
      );
}

class WorksStore {
  static const _channel = MethodChannel('inkframe/storage');

  final Directory? rootDir;
  final bool inMemory;
  final Map<String, Map<String, dynamic>> _memWorks = {};
  final Map<String, Uint8List> _memPreviews = {};
  MobileSettings _memSettings = const MobileSettings();
  Future<void> _queue = Future.value();

  WorksStore({this.rootDir, this.inMemory = false});

  static Future<WorksStore> openDefault() async {
    try {
      String? base;
      if (Platform.isAndroid) {
        try {
          base = await _channel.invokeMethod<String>('getAppDirectory');
        } on MissingPluginException {
          base = null;
        }
      } else if (Platform.isIOS || Platform.isMacOS) {
        final home = Platform.environment['HOME'];
        if (home != null && home.isNotEmpty) {
          base = '$home/Documents/InkFrameMobile';
        }
      } else if (Platform.isWindows) {
        final local = Platform.environment['LOCALAPPDATA'];
        if (local != null && local.isNotEmpty) {
          base = '$local/InkFrame/Mobile';
        }
      } else if (Platform.isLinux) {
        final home = Platform.environment['HOME'];
        if (home != null && home.isNotEmpty) {
          base = '$home/.local/share/inkframe_mobile';
        }
      }
      base ??= '${Directory.systemTemp.path}/inkframe_mobile';
      final dir = await Directory(base).create(recursive: true);
      await Directory('${dir.path}/works').create(recursive: true);
      return WorksStore(rootDir: dir);
    } catch (_) {
      return WorksStore(inMemory: true);
    }
  }

  Directory get _worksDir => Directory('${rootDir!.path}/works');

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _writeAtomic(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.$pid.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  Future<List<SavedWorkEntry>> listWorks() => _enqueue(() async {
        if (inMemory || rootDir == null) {
          final entries = _memWorks.values.map((json) {
            final id = json['id'] as String;
            return SavedWorkEntry(
              id: id,
              name: json['name'] as String? ?? '未命名作品',
              profileId: json['profile_id'] as String? ?? 'c4',
              starred: json['starred'] as bool? ?? false,
              updatedAt:
                  DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
                      DateTime.now(),
              previewPng: _memPreviews[id],
            );
          }).toList();
          entries.sort(_compareEntries);
          return entries;
        }

        if (!await _worksDir.exists()) return <SavedWorkEntry>[];
        final entries = <SavedWorkEntry>[];
        await for (final entity in _worksDir.list()) {
          if (entity is! File || !entity.path.endsWith('.meta.json')) continue;
          try {
            final json =
                jsonDecode(await entity.readAsString()) as Map<String, dynamic>;
            final id = json['id'] as String? ?? '';
            if (id.isEmpty) continue;
            final pngFile = File('${_worksDir.path}/$id.png');
            final pngBytes =
                await pngFile.exists() ? await pngFile.readAsBytes() : null;
            entries.add(SavedWorkEntry(
              id: id,
              name: json['name'] as String? ?? '未命名作品',
              profileId: json['profile_id'] as String? ?? 'c4',
              starred: json['starred'] as bool? ?? false,
              updatedAt:
                  DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
                      DateTime.now(),
              previewPng: pngBytes,
            ));
          } catch (_) {}
        }
        entries.sort(_compareEntries);
        return entries;
      });

  static int _compareEntries(SavedWorkEntry a, SavedWorkEntry b) {
    if (a.starred != b.starred) return a.starred ? -1 : 1;
    return b.updatedAt.compareTo(a.updatedAt);
  }

  Future<SavedWorkEntry> saveWork(MobileArtwork art, Uint8List previewPng) =>
      _enqueue(() async {
        art.updatedAt = DateTime.now();
        final entry = SavedWorkEntry(
          id: art.id,
          name: art.name,
          profileId: art.profile.id,
          starred: art.starred,
          updatedAt: art.updatedAt,
          previewPng: previewPng,
        );

        if (inMemory || rootDir == null) {
          _memWorks[art.id] = art.toJson();
          _memPreviews[art.id] = previewPng;
          return entry;
        }

        final meta = art.toJson(includeSource: false);
        final full = art.toJson(includeSource: true);
        await _writeAtomic(
          File('${_worksDir.path}/${art.id}.meta.json'),
          utf8.encode(jsonEncode(meta)),
        );
        await _writeAtomic(
          File('${_worksDir.path}/${art.id}.json'),
          utf8.encode(jsonEncode(full)),
        );
        await _writeAtomic(
          File('${_worksDir.path}/${art.id}.png'),
          previewPng,
        );
        return entry;
      });

  Future<MobileArtwork?> loadWork(String id) => _enqueue(() async {
        if (inMemory || rootDir == null) {
          final json = _memWorks[id];
          return json == null ? null : MobileArtwork.fromJson(json);
        }
        final file = File('${_worksDir.path}/$id.json');
        if (!await file.exists()) return null;
        final json =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        return MobileArtwork.fromJson(json);
      });

  Future<void> updateWorkMetadata(
    String id, {
    String? name,
    bool? starred,
  }) =>
      _enqueue(() async {
        if (inMemory || rootDir == null) {
          final json = _memWorks[id];
          if (json == null) return;
          if (name != null) json['name'] = name;
          if (starred != null) json['starred'] = starred;
          json['updatedAt'] = DateTime.now().toIso8601String();
          return;
        }

        final fullFile = File('${_worksDir.path}/$id.json');
        final metaFile = File('${_worksDir.path}/$id.meta.json');
        final now = DateTime.now().toIso8601String();
        for (final f in [metaFile, fullFile]) {
          if (!await f.exists()) continue;
          final json =
              jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          if (name != null) json['name'] = name;
          if (starred != null) json['starred'] = starred;
          json['updatedAt'] = now;
          await _writeAtomic(f, utf8.encode(jsonEncode(json)));
        }
      });

  Future<void> deleteWork(String id) => _enqueue(() async {
        if (inMemory || rootDir == null) {
          _memWorks.remove(id);
          _memPreviews.remove(id);
          return;
        }
        for (final ext in ['meta.json', 'json', 'png']) {
          final f = File('${_worksDir.path}/$id.$ext');
          if (await f.exists()) await f.delete();
        }
      });

  Future<MobileSettings> loadSettings() => _enqueue(() async {
        if (inMemory || rootDir == null) return _memSettings;
        final f = File('${rootDir!.path}/settings.json');
        if (!await f.exists()) return const MobileSettings();
        try {
          final json =
              jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          return MobileSettings.fromJson(json);
        } catch (_) {
          return const MobileSettings();
        }
      });

  Future<void> saveSettings(MobileSettings settings) => _enqueue(() async {
        if (inMemory || rootDir == null) {
          _memSettings = settings;
          return;
        }
        await _writeAtomic(
          File('${rootDir!.path}/settings.json'),
          utf8.encode(jsonEncode(settings.toJson())),
        );
      });
}
