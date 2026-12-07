import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'android_update_manifest.dart';
import 'android_update_transfer.dart';

Future<Uint8List?> fetchAndroidUpdateManifest() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    return await _fetch(client).timeout(const Duration(seconds: 15));
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List?> _fetch(HttpClient client) async {
  final response = await _response(
    client,
    AndroidUpdateManifest.manifestUri,
    AndroidUpdateManifest.allowsManifestRequest,
  );
  if (response.statusCode == HttpStatus.notFound) return null;
  _requireOk(response);
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > AndroidUpdateManifest.maxManifestBytes) {
      throw const FormatException('Metadados de atualização demasiado grandes');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

/// Prepares a file only. No permission request, installer or background work.
Future<File> downloadAndroidUpdate({
  required AndroidUpdateManifest release,
  required Directory privateCache,
  required String installedPackage,
  required int installedCode,
}) async {
  if (!release.isNewerFor(
      installedPackage: installedPackage, installedCode: installedCode)) {
    throw const FormatException('Esta versão não é uma atualização compatível');
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  client.autoUncompress = false;
  final deadline = Stopwatch()..start();
  try {
    final response = await _response(
      client,
      release.downloadUri,
      release.allowsDownloadRequest,
    ).timeout(const Duration(seconds: 20));
    _requireOk(response);
    if (response.contentLength >= 0 &&
        response.contentLength != release.sizeBytes) {
      throw const FormatException('O tamanho anunciado do APK não confere');
    }

    Stream<List<int>> limitedChunks() async* {
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (deadline.elapsed > const Duration(minutes: 4)) {
          throw TimeoutException('A transferência ultrapassou o tempo limite');
        }
        yield chunk;
      }
    }

    return await stageAndroidUpdate(
        release: release, privateCache: privateCache, chunks: limitedChunks());
  } finally {
    client.close(force: true);
  }
}

void _requireOk(HttpClientResponse response) {
  if (response.statusCode != HttpStatus.ok) {
    throw const HttpException('O canal de atualização não respondeu');
  }
}

Future<HttpClientResponse> _response(
  HttpClient client,
  Uri uri,
  bool Function(Uri) isAllowed,
) async {
  for (var attempt = 0; attempt < 4; attempt++) {
    if (!isAllowed(uri)) {
      throw const FormatException('Origem de atualização inválida');
    }
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (!const [301, 302, 303, 307, 308].contains(response.statusCode)) {
      return response;
    }
    final target = response.headers.value(HttpHeaders.locationHeader);
    if (target == null) break;
    uri = uri.resolve(target);
  }
  throw const HttpException('Redirecionamento de atualização inválido');
}

Future<String> downloadAndroidUpdateToken({
  required AndroidUpdateManifest release,
  required String privateCachePath,
  required String installedPackage,
  required int installedCode,
}) async {
  final file = await downloadAndroidUpdate(
    release: release,
    privateCache: Directory(privateCachePath),
    installedPackage: installedPackage,
    installedCode: installedCode,
  );
  return file.parent.uri.pathSegments.where((part) => part.isNotEmpty).last;
}
