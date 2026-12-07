import 'dart:convert';

/// Metadata only. The SHA checks transfer integrity; it is not a substitute
/// for checking the downloaded APK against the installed signing certificate.
final class AndroidUpdateManifest {
  static const format = 'flexoes-pro-android-update-v1';
  static const maxManifestBytes = 8192;
  static const maxApkBytes = 128 * 1024 * 1024;
  static const maxVersionCode = 2100000000;
  static const releaseAsset = 'Flexoes-Pro-Android.apk';
  static const _owner = 'jacobhortencio-droid';
  static const _repository = 'Pushups-pro';
  static Uri get manifestUri => Uri.https('github.com',
      '/$_owner/$_repository/releases/latest/download/flexoes-update.json');

  static bool allowsManifestRequest(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return false;
    }
    if (uri.host == 'release-assets.githubusercontent.com') return true;
    if (uri.host != 'github.com' || uri.hasQuery) return false;
    final path = uri.pathSegments;
    return path.length == 6 &&
        path[0] == _owner &&
        path[1] == _repository &&
        path[2] == 'releases' &&
        path[5] == 'flexoes-update.json' &&
        ((path[3] == 'latest' && path[4] == 'download') ||
            (path[3] == 'download' &&
                _releaseTag.stringMatch(path[4]) == path[4]));
  }

  bool allowsDownloadRequest(Uri uri) =>
      uri == downloadUri ||
      (uri.scheme == 'https' &&
          uri.port == 443 &&
          uri.host == 'release-assets.githubusercontent.com' &&
          uri.userInfo.isEmpty &&
          !uri.hasFragment);

  static final _releaseTag = RegExp(r'^android-v[1-9][0-9]{0,9}$');
  static final _package =
      RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$');
  static final _version =
      RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.]+)?$');
  static final _digest = RegExp(r'^[a-f0-9]{64}$');

  final String packageName;
  final String versionName;
  final int versionCode;
  final int sizeBytes;
  final String sha256;

  const AndroidUpdateManifest._({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.sizeBytes,
    required this.sha256,
  });

  /// The document cannot set the host, repository, tag scheme or filename.
  Uri get downloadUri => Uri.https('github.com',
      '/$_owner/$_repository/releases/download/android-v$versionCode/$releaseAsset');

  bool isNewerFor(
          {required String installedPackage, required int installedCode}) =>
      packageName == installedPackage &&
      installedCode > 0 &&
      versionCode > installedCode;

  static AndroidUpdateManifest decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxManifestBytes) throw _invalid();
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw _invalid();
    }
    if (decoded is! Map<String, dynamic> ||
        decoded.length != 6 ||
        decoded['format'] != format) {
      throw _invalid();
    }
    final package = decoded['packageName'];
    final name = decoded['versionName'];
    final versionCode = decoded['versionCode'];
    final size = decoded['sizeBytes'];
    final sha = decoded['sha256'];
    if (package is! String ||
        package.length > 150 ||
        _package.stringMatch(package) != package ||
        name is! String ||
        name.length > 40 ||
        _version.stringMatch(name) != name ||
        versionCode is! int ||
        versionCode <= 0 ||
        versionCode > maxVersionCode ||
        size is! int ||
        size <= 0 ||
        size > maxApkBytes ||
        sha is! String ||
        sha.length != 64 ||
        _digest.stringMatch(sha) != sha) {
      throw _invalid();
    }
    return AndroidUpdateManifest._(
        packageName: package,
        versionName: name,
        versionCode: versionCode,
        sizeBytes: size,
        sha256: sha);
  }

  static FormatException _invalid() =>
      const FormatException('Metadados de atualização inválidos');
}
