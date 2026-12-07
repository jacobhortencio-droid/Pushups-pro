import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_update_fetch_stub.dart'
    if (dart.library.io) 'android_update_fetch_io.dart';
import 'android_update_manifest.dart';

enum AndroidUpdateStatus { unconfigured, noRelease, current, available }

enum AndroidInstallStatus { opened, permissionRequired, rejected, notOpened }

final class AndroidStagedUpdate {
  const AndroidStagedUpdate(this.release, this.token);
  final AndroidUpdateManifest release;
  final String token;
}

typedef AndroidUpdateResult = ({
  AndroidUpdateStatus status,
  AndroidUpdateManifest? release,
});

abstract final class AndroidUpdateCheck {
  static const _package = String.fromEnvironment('FLEXOES_RELEASE_PACKAGE');
  static const _signer =
      String.fromEnvironment('FLEXOES_RELEASE_SIGNER_SHA256');
  static const _enabled = bool.fromEnvironment('FLEXOES_ENABLE_RELEASE_CHECK');
  static const _channel = MethodChannel('flexoes_pro/update_identity');
  static bool _downloading = false;
  static const _installer = MethodChannel('flexoes_pro/update_installer');

  static const installationEnabled =
      bool.fromEnvironment('FLEXOES_ENABLE_RELEASE_INSTALL');

  static bool get enabled =>
      kReleaseMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      _enabled &&
      _package.isNotEmpty &&
      _signer.length == 64;

  static bool get localLab => _package.endsWith('.upgradelab');

  static Future<String> _fixtureDirectory() async {
    final path = await _installer.invokeMethod<String>('localFixtureDirectory');
    if (path == null || path.isEmpty) {
      throw const FormatException('Canal local de ensaio indisponível');
    }
    return path;
  }

  static Future<AndroidUpdateResult> check() async {
    if (!enabled) return _unconfigured;
    final identity =
        await _channel.invokeMapMethod<String, Object?>('identity');
    return checkRelease(
      identity: identity,
      approvedPackage: _package,
      approvedSigner: _signer,
      fetch: localLab
          ? () async => readAndroidLabManifest(await _fixtureDirectory())
          : fetchAndroidUpdateManifest,
    );
  }

  static Future<AndroidStagedUpdate> download(
      AndroidUpdateManifest offer) async {
    if (!enabled || !installationEnabled) {
      throw UnsupportedError('Canal de instalação desativado');
    }
    if (_downloading) throw const FormatException('Transferência em curso');
    _downloading = true;
    try {
      final identity =
          await _channel.invokeMapMethod<String, Object?>('identity');
      final installedCode = _approvedCode(identity, _package, _signer);
      if (installedCode == null ||
          !offer.isNewerFor(
              installedPackage: _package, installedCode: installedCode)) {
        throw const FormatException('Oferta incompatível');
      }
      final directory = await _installer.invokeMethod<String>(
          'prepareDownload', offer.sizeBytes);
      if (directory == null || directory.isEmpty) {
        throw const FormatException('Cache privada indisponível');
      }
      final token = await downloadAndroidUpdateToken(
        release: offer,
        privateCachePath: directory,
        installedPackage: _package,
        installedCode: installedCode,
        localFixturePath: localLab ? await _fixtureDirectory() : null,
      );
      return AndroidStagedUpdate(offer, token);
    } finally {
      _downloading = false;
    }
  }

  static Future<AndroidInstallStatus> install(
      AndroidStagedUpdate staged) async {
    if (!enabled || !installationEnabled) return AndroidInstallStatus.notOpened;
    final offer = staged.release;
    final response = await _installer.invokeMethod<String>('install', {
      'token': staged.token,
      'packageName': offer.packageName,
      'versionName': offer.versionName,
      'versionCode': offer.versionCode,
      'sizeBytes': offer.sizeBytes,
      'sha256': offer.sha256,
      'signer': _signer,
    });
    return switch (response) {
      'opened' => AndroidInstallStatus.opened,
      'permissionRequired' => AndroidInstallStatus.permissionRequired,
      'rejected' => AndroidInstallStatus.rejected,
      _ => AndroidInstallStatus.notOpened,
    };
  }

  static Future<bool> openInstallSettings() async =>
      enabled &&
      installationEnabled &&
      (await _installer.invokeMethod<bool>('openInstallSettings') ?? false);

  static const AndroidUpdateResult _unconfigured =
      (status: AndroidUpdateStatus.unconfigured, release: null);

  @visibleForTesting
  static Future<AndroidUpdateResult> checkRelease({
    required Map<String, Object?>? identity,
    required String approvedPackage,
    required String approvedSigner,
    required Future<List<int>?> Function() fetch,
  }) async {
    final installedCode =
        _approvedCode(identity, approvedPackage, approvedSigner);
    if (installedCode == null) return _unconfigured;
    final data = await fetch();
    if (data == null) {
      return (status: AndroidUpdateStatus.noRelease, release: null);
    }
    final release = AndroidUpdateManifest.decode(data);
    if (release.packageName != approvedPackage) {
      throw const FormatException('Pacote de atualização incompatível');
    }
    if (!release.isNewerFor(
        installedPackage: approvedPackage, installedCode: installedCode)) {
      return (status: AndroidUpdateStatus.current, release: null);
    }
    return (status: AndroidUpdateStatus.available, release: release);
  }

  static int? _approvedCode(
      Map<String, Object?>? identity, String pkg, String signer) {
    final code = identity?['versionCode'];
    return identity?['packageName'] == pkg &&
            identity?['sha256'] == signer &&
            identity?['debuggable'] == false &&
            code is int &&
            code > 0 &&
            RegExp(r'^[a-f0-9]{64}$').stringMatch(signer) == signer
        ? code
        : null;
  }
}
