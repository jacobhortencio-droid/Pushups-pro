import 'dart:io';

import 'package:crypto/crypto.dart';

import 'android_update_manifest.dart';

/// Writes only into a new directory beneath the supplied app-private cache.
/// A transfer hash proves the bytes match the offer, not that the APK is
/// signed by the installed app. Check identity again before installation.
Future<File> stageAndroidUpdate({
  required AndroidUpdateManifest release,
  required Directory privateCache,
  required Stream<List<int>> chunks,
}) async {
  final directory = await privateCache.createTemp('flex-update-');
  final partial = File('${directory.path}/download.part');
  try {
    final hash = _DigestResult();
    final input = sha256.startChunkedConversion(hash);
    final writer = await partial.open(mode: FileMode.write);
    var received = 0;
    try {
      await for (final chunk in chunks) {
        if (received + chunk.length > release.sizeBytes) {
          throw const FormatException('O APK excede o tamanho anunciado');
        }
        received += chunk.length;
        input.add(chunk);
        await writer.writeFrom(chunk);
      }
    } finally {
      await writer.close();
    }
    input.close();
    if (received != release.sizeBytes ||
        hash.value?.toString() != release.sha256) {
      throw const FormatException('A transferência do APK não conferiu');
    }
    return await partial
        .rename('${directory.path}/${AndroidUpdateManifest.releaseAsset}');
  } catch (_) {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // A failure removing our private partial must not hide the initial
      // error. No caller gets an APK path on either failure.
    }
    rethrow;
  }
}

class _DigestResult implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
