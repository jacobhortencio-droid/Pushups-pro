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

  testWidgets('consulta, transferência e instalação exigem toques distintos',
      (tester) async {
    final offer = AndroidUpdateManifest.decode(manifest(pkg, 11));
    final download = Completer<AndroidStagedUpdate>();
    final staged = AndroidStagedUpdate(offer, 'flex-update-Aa0012');
    var downloads = 0;
    var installs = 0;
    var settings = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: AndroidUpdatePanel(
        check: () async =>
            (status: AndroidUpdateStatus.available, release: offer),
        download: (selected) {
          expect(selected, same(offer));
          downloads++;
          return download.future;
        },
        install: (selected) async {
          expect(selected, same(staged));
          installs++;
          return installs == 1
              ? AndroidInstallStatus.permissionRequired
              : AndroidInstallStatus.opened;
        },
        openInstallSettings: () async {
          settings++;
          return true;
        },
      )),
    ));
    expect(find.text('Descarregar atualização'), findsNothing);
    await tester.tap(find.text('Verificar atualização'));
    await tester.pump();
    expect(downloads, 0);
    final get = find.widgetWithText(FilledButton, 'Descarregar atualização');
    await tester.tap(get);
    await tester.pump();
    expect(tester.widget<FilledButton>(get).onPressed, isNull);
    expect(find.text('Instalar'), findsNothing);
    expect(downloads, 1);
    download.complete(staged);
    await tester.pump();
    expect(installs, 0);
    await tester.tap(find.text('Instalar'));
    await tester.pump();
    expect(settings, 0);
    await tester.tap(find.text('Abrir definições do Android'));
    await tester.pump();
    expect(settings, 1);
    expect(installs, 1);
    await tester.tap(find.text('Instalar'));
    await tester.pump();
    expect(installs, 2);
    expect(
        find.textContaining('Confirma no Android ou cancela'), findsOneWidget);
    expect(find.textContaining('instalada'), findsNothing);
  });

  testWidgets('falha de rede e ficheiro rejeitado nunca simulam instalação',
      (tester) async {
    final offer = AndroidUpdateManifest.decode(manifest(pkg, 11));
    var downloads = 0;
    var installs = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: AndroidUpdatePanel(
        check: () async =>
            (status: AndroidUpdateStatus.available, release: offer),
        download: (_) async {
          if (++downloads == 1) throw const FormatException('transfer failed');
          return AndroidStagedUpdate(offer, 'flex-update-Aa0012');
        },
        install: (_) async {
          installs++;
          return AndroidInstallStatus.rejected;
        },
        openInstallSettings: () async => false,
      )),
    ));
    await tester.tap(find.text('Verificar atualização'));
    await tester.pump();
    await tester.tap(find.text('Descarregar atualização'));
    await tester.pump();
    expect(find.text('Instalar'), findsNothing);
    expect(installs, 0);
    await tester.tap(find.text('Descarregar atualização'));
    await tester.pump();
    await tester.tap(find.text('Instalar'));
    await tester.pump();
    expect(installs, 1);
    expect(find.text('Instalar'), findsNothing);
    expect(find.textContaining('A aplicação não foi alterada'), findsOneWidget);
  });

  testWidgets('canal só de consulta não apresenta instalação', (tester) async {
    final offer = AndroidUpdateManifest.decode(manifest(pkg, 11));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: AndroidUpdatePanel(
        check: () async =>
            (status: AndroidUpdateStatus.available, release: offer),
      )),
    ));
    await tester.tap(find.text('Verificar atualização'));
    await tester.pump();
    expect(
        find.textContaining('Este canal só permite consultar'), findsOneWidget);
    expect(find.text('Descarregar atualização'), findsNothing);
    expect(find.text('Instalar'), findsNothing);
  });
}
