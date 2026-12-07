import 'dart:io';
import 'dart:typed_data';

import 'android_update_manifest.dart';

Future<Uint8List?> fetchAndroidUpdateManifest() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    return await _fetch(client).timeout(const Duration(seconds: 15));
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List?> _fetch(HttpClient client) async {
  var uri = AndroidUpdateManifest.manifestUri;
  for (var attempt = 0; attempt < 4; attempt++) {
    if (!AndroidUpdateManifest.allowsManifestRequest(uri)) {
      throw const FormatException('Origem de atualização inválida');
    }
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode == HttpStatus.notFound) return null;
    if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
      final target = response.headers.value(HttpHeaders.locationHeader);
      if (target == null) break;
      uri = uri.resolve(target);
      continue;
    }
    if (response.statusCode != HttpStatus.ok) {
      throw const HttpException('O canal de atualização não respondeu');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length >
          AndroidUpdateManifest.maxManifestBytes) {
        throw const FormatException(
            'Metadados de atualização demasiado grandes');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
  throw const HttpException('Redirecionamento de atualização inválido');
}
