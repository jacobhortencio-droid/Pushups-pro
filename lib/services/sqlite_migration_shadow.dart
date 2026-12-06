import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'sqlite_migration_source.dart';

enum ShadowStageOutcome { noSource, created, reused }

/// Explicit developer-only shadow staging. No call from the app startup, no
/// activation API and no source changes. A receipt is not a cutover permit.
abstract final class SqliteMigrationShadow {
  static const channel = MethodChannel('flexoes_pro/training_sqlite_shadow');
  static const maxBytes = 32 * 1024 * 1024;
  static bool _staging = false;

  static bool get supported =>
      kDebugMode && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<ShadowStageOutcome> stageCurrent() async {
    if (!supported) throw StateError('Shadow staging is unavailable');
    if (_staging) throw StateError('Shadow staging is already in progress');
    _staging = true;
    try {
      final snapshot = await SqliteMigrationSource.capture();
      if (snapshot.original.isEmpty) return ShadowStageOutcome.noSource;
      final bytes = snapshot.original.values.fold<int>(
        0,
        (sum, value) => sum + value.length,
      );
      if (bytes > maxBytes) {
        throw const FormatException(
            'O snapshot excede o limite de cópia em sombra');
      }

      // Re-read before handing off and again after native commit/read-back.
      // Writers are not frozen here: a source change invalidates the receipt
      // but leaves the write-once shadow quarantined for later inspection.
      await SqliteMigrationSource.verifyStillCurrent(snapshot);
      final receipt = await channel.invokeMapMethod<String, Object?>('stage', {
        'sourceVersion': snapshot.sourceVersion,
        'fingerprint': snapshot.fingerprint,
        'original': snapshot.original,
      });
      if (receipt == null ||
          receipt['fingerprint'] != snapshot.fingerprint ||
          receipt['sourceVersion'] != snapshot.sourceVersion ||
          receipt['valueCount'] != snapshot.original.length) {
        throw const FormatException('A cópia em sombra não conferiu');
      }
      final outcome = switch (receipt['status']) {
        'created' => ShadowStageOutcome.created,
        'reused' => ShadowStageOutcome.reused,
        _ => throw const FormatException('Recibo de cópia em sombra inválido'),
      };
      await SqliteMigrationSource.verifyStillCurrent(snapshot);
      return outcome;
    } finally {
      _staging = false;
    }
  }
}
