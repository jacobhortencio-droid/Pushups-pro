import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_update_fetch_stub.dart'
    if (dart.library.io) 'android_update_fetch_io.dart';
import 'android_update_manifest.dart';

enum AndroidUpdateStatus { unconfigured, noRelease, current, available }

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

  static bool get enabled =>
      kReleaseMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      _enabled &&
      _package.isNotEmpty &&
      _signer.length == 64;

  static Future<AndroidUpdateResult> check() async {
    if (!enabled) return _unconfigured;
    final identity =
        await _channel.invokeMapMethod<String, Object?>('identity');
    return checkRelease(
      identity: identity,
      approvedPackage: _package,
      approvedSigner: _signer,
      fetch: fetchAndroidUpdateManifest,
    );
  }

  static const AndroidUpdateResult _unconfigured =
      (status: AndroidUpdateStatus.unconfigured, release: null);

  @visibleForTesting
  static Future<AndroidUpdateResult> checkRelease({
    required Map<String, Object?>? identity,
    required String approvedPackage,
    required String approvedSigner,
    required Future<List<int>?> Function() fetch,
  }) async {
    final installedCode = identity?['versionCode'];
    if (identity?['packageName'] != approvedPackage ||
        identity?['sha256'] != approvedSigner ||
        identity?['debuggable'] != false ||
        installedCode is! int ||
        installedCode <= 0 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(approvedSigner)) {
      return _unconfigured;
    }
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
}
