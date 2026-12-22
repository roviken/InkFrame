import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'artwork.dart';

class Library {
  final Directory folder;
  Library(this.folder);

  static Future<Library> open() async {
    final env = Platform.environment;
    final root = Platform.isWindows
        ? env['LOCALAPPDATA']!
        : '${env['HOME']!}/Library/Application Support';
    return Library(
        await Directory('$root/InkFrame/Studio').create(recursive: true));
  }

  File file(String key) => File('${folder.path}/$key');
  Future<void> _pending = Future.value();
  Future<void> get pending => _pending;
  Future<void> store(String key, Object data) {
    final operation = _pending.then((_) async {
      final temp = file('$key.$pid.tmp');
      final json =
          data is _Payload ? await compute(_encode, data) : jsonEncode(data);
      await temp.writeAsString(json, flush: true);
      await temp.rename(file(key).path);
    });
    // A failed write is reported to its caller, without blocking later saves.
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  Future<Map<String, dynamic>> read(String key) async =>
      jsonDecode(await file(key).readAsString());

  Future<void> save(Artwork art, String key,
      {Uint8List? preview, bool? changed, bool? saved}) async {
    await store(
        key,
        _Payload({
          ...art.toJson(),
          if (changed != null) 'changed': changed,
          if (saved != null) 'saved': saved
        }, art.bytes, preview));
  }

  final _summaries = <String, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> summary(String key) {
    if (_summaries.length >= 40 && !_summaries.containsKey(key))
      _summaries.remove(_summaries.keys.first);
    return _summaries.putIfAbsent(key, () => compute(_summary, file(key).path));
  }

  Future<(Artwork, bool, bool)> loadDocument(String key) async {
    final (data, bytes) = await compute(_decode, file(key).path);
    return (
      Artwork.fromJson(data, bytes),
      data['changed'] as bool? ?? true,
      data['saved'] as bool? ?? false
    );
  }

  Future<Artwork> load(String key) async => (await loadDocument(key)).$1;

  Future<Set<String>> purge(Set<String> keys) {
    final targets = Set.of(keys);
    final operation = _pending.then((_) async {
      final catalog = await read('catalog');
      final removed = <String>{};
      for (final key in targets) {
        if (!RegExp(r'^\d+\.inkframe$').hasMatch(key) ||
            catalog[key] is! Map ||
            catalog[key]['trash'] != true) continue;
        try {
          await file(key).delete();
        } on PathNotFoundException {
          // Already removed outside the app.
        } on FileSystemException {
          continue;
        }
        _summaries.remove(key);
        removed.add(key);
      }
      return removed;
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<List<String>> list() async {
    final names = await folder
        .list()
        .map((e) => e.uri.pathSegments.last)
        .where((s) => s.endsWith('.inkframe'))
        .toList();
    return names..sort((a, b) => b.compareTo(a));
  }
}

Future<(Map<String, dynamic>, Uint8List?)> _decode(String path) async {
  final Map<String, dynamic> data = jsonDecode(await File(path).readAsString());
  return (
    data,
    data['source'] == null ? null : base64Decode(data.remove('source'))
  );
}

class _Payload {
  final Map<String, dynamic> metadata;
  final Uint8List? source, preview;
  _Payload(this.metadata, this.source, this.preview);
}

String _encode(_Payload data) => jsonEncode({
      ...data.metadata,
      if (data.source != null) 'source': base64Encode(data.source!),
      if (data.preview != null) 'preview': base64Encode(data.preview!),
    });
Future<Map<String, dynamic>> _summary(String path) async {
  final data = jsonDecode(await File(path).readAsString());
  return {
    'name': data['name'] as String,
    'profile': data['profile'] as String,
    'preview': base64Decode(data['preview'])
  };
}
