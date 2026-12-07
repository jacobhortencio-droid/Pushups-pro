import 'dart:async';
import 'dart:convert';

import 'package:flexoes_pro/core/widgets/android_update_panel.dart';
import 'package:flexoes_pro/services/android_update_check.dart';
import 'package:flexoes_pro/services/android_update_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pkg = 'ao.flexoespro.android';
  final signer = 'a' * 64;
  final identity = <String, Object?>{
    'packageName': pkg,
    'versionCode': 10,
    'sha256': signer,
    'debuggable': false,
  };
  List<int> manifest(String package, int versionCode) =>
      utf8.encode(jsonEncode({
        'format': 'flexoes-pro-android-update-v1',
        'packageName': package,
        'versionName': '1.12.0',
        'versionCode': versionCode,
        'sizeBytes': 100,
        'sha256': 'b' * 64,
      }));

  test('sem certificado e pacote aprovados nem consulta a rede', () async {
    var fetches = 0;
    for (final installed in [
      null,
      {...identity, 'sha256': 'c' * 64},
      {...identity, 'versionCode': null},
      {...identity, 'debuggable': true},
      {...identity, 'packageName': '$pkg.teste.v15.fix'},
    ]) {
      final result = await AndroidUpdateCheck.checkRelease(
        identity: installed,
        approvedPackage: pkg,
        approvedSigner: signer,
        fetch: () async {
          fetches++;
          return manifest(pkg, 11);
        },
      );
      expect(result.status, AndroidUpdateStatus.unconfigured);
    }
    expect(fetches, 0);
  });

  test('mostra só a versão mais nova e nunca propõe trocar de pacote',
      () async {
    Future<AndroidUpdateResult> check(List<int>? result) =>
        AndroidUpdateCheck.checkRelease(
          identity: identity,
          approvedPackage: pkg,
          approvedSigner: signer,
          fetch: () async => result,
        );
    expect((await check(null)).status, AndroidUpdateStatus.noRelease);
    expect((await check(manifest(pkg, 9))).status, AndroidUpdateStatus.current);
    expect(
        (await check(manifest(pkg, 10))).status, AndroidUpdateStatus.current);
    final result = await check(manifest(pkg, 11));
    expect(result.release?.versionCode, 11);
    expect(result.status, AndroidUpdateStatus.available);
    await expectLater(check(manifest('$pkg.other', 11)), throwsFormatException);
  });

  test('o manifesto não pode levar a host, esquema ou caminho alheio', () {
    expect(
        AndroidUpdateManifest.allowsManifestRequest(
            AndroidUpdateManifest.manifestUri),
        isTrue);
    for (final target in [
      'http://github.com/jacobhortencio-droid/Pushups-pro/releases/latest/download/flexoes-update.json',
      'https://github.com:444/jacobhortencio-droid/Pushups-pro/releases/latest/download/flexoes-update.json',
      'https://token@github.com/jacobhortencio-droid/Pushups-pro/releases/latest/download/flexoes-update.json',
      'https://github.com/jacobhortencio-droid/HJ-STREAMING-/releases/latest/download/flexoes-update.json',
      'https://github.com/jacobhortencio-droid/Pushups-pro/releases/download/%2e%2e%2foutro/flexoes-update.json',
      'https://release-assets.githubusercontent.com.evil.invalid/asset',
    ]) {
      expect(AndroidUpdateManifest.allowsManifestRequest(Uri.parse(target)),
          isFalse,
          reason: target);
    }
  });

  testWidgets('a verificação exige toque e não duplica pedidos',
      (tester) async {
    var checks = 0;
    final result = Completer<AndroidUpdateResult>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AndroidUpdatePanel(check: () {
        checks++;
        return result.future;
      })),
    ));
    expect(checks, 0);
    final action = find.widgetWithText(OutlinedButton, 'Verificar atualização');
    await tester.tap(action);
    await tester.pump();
    expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
    expect(checks, 1);
    result.complete((status: AndroidUpdateStatus.noRelease, release: null));
    await tester.pump();
    expect(
        find.text('Ainda não há versão publicada no canal.'), findsOneWidget);
  });
}
