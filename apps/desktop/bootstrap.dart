import 'dart:io';

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent;
  final missing = ['windows', 'macos']
      .where((name) => !Directory('${root.path}/$name').existsSync())
      .toList();
  if (missing.isEmpty) return;

  final temp = await root.createTemp('.runner-');
  try {
    final process = await Process.start(
      'flutter',
      [
        'create',
        '--no-pub',
        '--project-name=inkframe_studio',
        '--platforms=${missing.join(",")}',
        temp.path,
      ],
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await process.exitCode;
    if (exitCode != 0) return;
    for (final platform in missing) {
      await Directory('${temp.path}/$platform').rename('${root.path}/$platform');
    }
  } finally {
    await temp.delete(recursive: true);
  }
}
