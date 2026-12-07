import 'dart:convert';
import 'dart:io';

import 'package:flexoes_pro/services/android_update_fetch_io.dart';
import 'package:flexoes_pro/services/android_update_manifest.dart';
import 'package:flexoes_pro/services/android_update_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final offer = AndroidUpdateManifest.decode(utf8.encode(jsonEncode({
    'format': AndroidUpdateManifest.format,
    'packageName': 'ao.flexoespro.android',
    'versionName': '1.12.0',
    'versionCode': 2016,
    'sizeBytes': 3,
    'sha256':
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  })));

  late Directory cache;
  setUp(() async => cache = await Directory.systemTemp.createTemp('flex-apk-'));
  tearDown(() async => cache.delete(recursive: true));

  test('só devolve APK fechado quando tamanho e hash conferem', () async {
    final file = await stageAndroidUpdate(
        release: offer,
        privateCache: cache,
        chunks: Stream.fromIterable([utf8.encode('a'), utf8.encode('bc')]));
    expect(file.path, endsWith(AndroidUpdateManifest.releaseAsset));
    expect(await file.readAsString(), 'abc');
    expect(await file.parent.list().length, 1);
  });

  for (final (reason, chunks) in <(String, List<List<int>>)>[
    ('truncado', [utf8.encode('ab')]),
    ('alterado', [utf8.encode('abd')]),
    ('maior', [utf8.encode('ab'), utf8.encode('cd')]),
  ]) {
    test('recusa APK $reason e limpa o ficheiro parcial', () async {
      await expectLater(
          stageAndroidUpdate(
              release: offer,
              privateCache: cache,
              chunks: Stream.fromIterable(chunks)),
          throwsFormatException);
      expect(await cache.list().isEmpty, isTrue);
    });
  }

  test('erro de rede limpa o parcial e preserva outros ficheiros', () async {
    final unrelated =
        await File('${cache.path}/outro').writeAsString('original');
    Stream<List<int>> broken() async* {
      yield utf8.encode('ab');
      throw const SocketException('simulated');
    }

    await expectLater(
        stageAndroidUpdate(
            release: offer, privateCache: cache, chunks: broken()),
        throwsA(isA<SocketException>()));
    expect(await cache.list().length, 1);
    expect(await unrelated.readAsString(), 'original');
  });

  test('uma oferta de outro pacote é rejeitada antes do descarregamento',
      () async {
    await expectLater(
        downloadAndroidUpdate(
            release: offer,
            privateCache: cache,
            installedPackage: 'ao.flexoespro.android.teste',
            installedCode: 2015),
        throwsFormatException);
    expect(await cache.list().isEmpty, isTrue);
  });

  test('download não aceita outro repositório nem CDN imitado', () {
    expect(offer.allowsDownloadRequest(offer.downloadUri), isTrue);
    expect(
        offer.allowsDownloadRequest(
            Uri.https('release-assets.githubusercontent.com', '/asset')),
        isTrue);
    for (final url in [
      'https://github.com/jacobhortencio-droid/HJ-STREAMING-/releases/download/android-v2016/Flexoes-Pro-Android.apk',
      'https://github.com/jacobhortencio-droid/Pushups-pro/releases/download/android-v2017/Flexoes-Pro-Android.apk',
      'https://release-assets.githubusercontent.com.invalid/asset',
    ]) {
      expect(offer.allowsDownloadRequest(Uri.parse(url)), isFalse);
    }
  });

  final labOffer = AndroidUpdateManifest.decode(utf8.encode(jsonEncode({
    'format': AndroidUpdateManifest.format,
    'packageName': 'ao.flexoespro.android.upgradelab',
    'versionName': '1.12.0',
    'versionCode': 2016,
    'sizeBytes': 3,
    'sha256': offer.sha256,
  })));

  test('manifesto local tem nome fixo e leitura limitada', () async {
    expect(await readAndroidLabManifest(cache.path), isNull);
    final file = File('${cache.path}/flexoes-update.json');
    await file.writeAsString('abc');
    expect(await readAndroidLabManifest(cache.path), utf8.encode('abc'));
    await file.writeAsBytes(
        List.filled(AndroidUpdateManifest.maxManifestBytes + 1, 1));
    await expectLater(
        readAndroidLabManifest(cache.path), throwsFormatException);
    final renamed = await file.rename('${cache.path}/different.json');
    await Link(file.path).create(renamed.path);
    await expectLater(
        readAndroidLabManifest(cache.path), throwsFormatException);
  });

  test('só o laboratório prepara ficheiros locais, com o mesmo hash', () async {
    final fixture = await Directory('${cache.path}/fixture').create();
    final staging = await Directory('${cache.path}/stage').create();
    final apk = File('${fixture.path}/${AndroidUpdateManifest.releaseAsset}');
    await apk.writeAsString('abc');

    Future<String> stage(AndroidUpdateManifest version, String? source) =>
        downloadAndroidUpdateToken(
          release: version,
          privateCachePath: staging.path,
          installedPackage: version.packageName,
          installedCode: 2015,
          localFixturePath: source,
        );

    await expectLater(stage(offer, fixture.path), throwsFormatException);
    await expectLater(stage(labOffer, null), throwsFormatException);
    expect(await staging.list().isEmpty, isTrue);
    await apk.writeAsString('abd');
    await expectLater(stage(labOffer, fixture.path), throwsFormatException);
    expect(await staging.list().isEmpty, isTrue);
    await apk.writeAsString('abc');
    final token = await stage(labOffer, fixture.path);
    expect(token, matches(r'^flex-update-[A-Za-z0-9]{6,24}$'));
    expect(
        await File(
                '${staging.path}/$token/${AndroidUpdateManifest.releaseAsset}')
            .readAsString(),
        'abc');
  });
}
