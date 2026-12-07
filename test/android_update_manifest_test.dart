import 'dart:convert';

import 'package:flexoes_pro/services/android_update_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final approved = {
    'format': 'flexoes-pro-android-update-v1',
    'packageName': 'ao.flexoespro.android',
    'versionName': '1.12.0',
    'versionCode': 2016,
    'sizeBytes': 3,
    'sha256':
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  };

  AndroidUpdateManifest read(Map<String, Object> data) =>
      AndroidUpdateManifest.decode(utf8.encode(jsonEncode(data)));

  test('confere o formato e só propõe versões mais novas para o mesmo pacote',
      () {
    final manifest = read(approved);
    expect(
        manifest.isNewerFor(
            installedPackage: 'ao.flexoespro.android', installedCode: 2015),
        isTrue);
    expect(
        manifest.isNewerFor(
            installedPackage: 'ao.flexoespro.android', installedCode: 2016),
        isFalse);
    expect(
        manifest.isNewerFor(
            installedPackage: 'ao.flexoespro.android', installedCode: 2017),
        isFalse);
    expect(
        manifest.isNewerFor(
            installedPackage: 'ao.flexoespro.android.teste',
            installedCode: 2015),
        isFalse);
    expect(manifest.downloadUri.toString(),
        'https://github.com/jacobhortencio-droid/Pushups-pro/releases/download/android-v2016/Flexoes-Pro-Android.apk');
  });

  test('rejeita repos, URLs, digests e limites fora do contrato', () {
    for (final rejected in <Map<String, Object>>[
      {...approved, 'downloadUrl': 'https://example.invalid/other.apk'},
      {...approved, 'packageName': 'ao.flexoespro.android\n'},
      {...approved, 'versionName': '1.12.0\n'},
      {...approved, 'versionCode': 2016.0},
      {...approved, 'versionCode': AndroidUpdateManifest.maxVersionCode + 1},
      {...approved, 'sizeBytes': 0},
      {...approved, 'sizeBytes': AndroidUpdateManifest.maxApkBytes + 1},
      {...approved, 'sha256': 'not-a-digest'},
    ]) {
      expect(() => read(rejected), throwsFormatException);
    }
    expect(() => AndroidUpdateManifest.decode([0xff]), throwsFormatException);
    expect(
        () => AndroidUpdateManifest.decode(
            List.filled(AndroidUpdateManifest.maxManifestBytes + 1, 0x20)),
        throwsFormatException);
  });
}
