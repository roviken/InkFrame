import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

final class GitHubReleaseInfo {
  final String tagName;
  final String version;
  final String assetName;
  final Uri downloadUrl;
  final String releaseNotes;

  const GitHubReleaseInfo({
    required this.tagName,
    required this.version,
    required this.assetName,
    required this.downloadUrl,
    required this.releaseNotes,
  });
}

abstract interface class HttpBytesFetcher {
  Future<String> getText(Uri uri);
  Future<Uint8List> getBytes(
      Uri uri, void Function(int received, int total)? onProgress);
}

class DartIoHttpFetcher implements HttpBytesFetcher {
  @override
  Future<String> getText(Uri uri) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'InkFrame-Studio');
      final resp = await req.close();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      return await resp.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  }

  @override
  Future<Uint8List> getBytes(
      Uri uri, void Function(int received, int total)? onProgress) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'InkFrame-Studio');
      final resp = await req.close();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      final total = resp.contentLength;
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in resp) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } finally {
      client.close();
    }
  }
}

class OtaDownloader {
  final String owner;
  final String repo;
  final HttpBytesFetcher fetcher;

  OtaDownloader({
    this.owner = 'InkFrame',
    this.repo = 'InkFrame',
    HttpBytesFetcher? fetcher,
  }) : fetcher = fetcher ?? DartIoHttpFetcher();

  Future<GitHubReleaseInfo?> fetchLatestRelease({String model = 'C4'}) async {
    final uri =
        Uri.parse('https://api.github.com/repos/$owner/$repo/releases/latest');
    final body = await fetcher.getText(uri);
    final json = jsonDecode(body) as Map<String, dynamic>;
    final tag = json['tag_name'] as String? ?? '';
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    final notes = json['body'] as String? ?? '';
    final assets = json['assets'] as List<dynamic>? ?? const [];

    final prefix = 'InkFrame-$model-';
    for (final item in assets) {
      if (item is! Map<String, dynamic>) continue;
      final name = item['name'] as String? ?? '';
      final urlStr = item['browser_download_url'] as String? ?? '';
      if (name.startsWith(prefix) &&
          name.endsWith('.ifw') &&
          urlStr.isNotEmpty) {
        return GitHubReleaseInfo(
          tagName: tag,
          version: version,
          assetName: name,
          downloadUrl: Uri.parse(urlStr),
          releaseNotes: notes,
        );
      }
    }
    return null;
  }

  Future<Uint8List> downloadIfw(
    GitHubReleaseInfo release, {
    void Function(int received, int total)? onProgress,
  }) {
    return fetcher.getBytes(release.downloadUrl, onProgress);
  }
}
