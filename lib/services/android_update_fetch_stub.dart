import 'dart:typed_data';

import 'android_update_manifest.dart';

Future<Uint8List?> fetchAndroidUpdateManifest() async =>
    throw UnsupportedError('Android update check unavailable');

Future<String> downloadAndroidUpdateToken({
  required AndroidUpdateManifest release,
  required String privateCachePath,
  required String installedPackage,
  required int installedCode,
}) async =>
    throw UnsupportedError('Android update download unavailable');
