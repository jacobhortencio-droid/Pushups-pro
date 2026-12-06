import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'history_index.dart';
import 'sqlite_migration_source.dart';

enum ShadowStageOutcome { noSource, created, reused }

typedef ShadowHistoryCheck = ({int rowCount, int pageCount});

/// Explicit developer-only shadow staging. No call from the app startup, no
/// activation API and no source changes. A receipt is not a cutover permit.
abstract final class SqliteMigrationShadow {
  static const channel = MethodChannel('flexoes_pro/training_sqlite_shadow');
  static const maxBytes = 32 * 1024 * 1024;
  static const _maxHistoryRows = 50000;
  static const _maxIdBytes = 1024;
  static const _maxTotalIdBytes = 8 * 1024 * 1024;
  static bool _staging = false;

  static bool get supported =>
      kDebugMode && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<ShadowStageOutcome> stageCurrent() => _withSnapshot(
        noSource: ShadowStageOutcome.noSource,
        operation: (snapshot) async {
          final receipt = await channel.invokeMapMethod<String, Object?>(
            'stage',
            _wireSnapshot(snapshot),
          );
          _verifyReceipt(snapshot, receipt);
          return switch (receipt?['status']) {
            'created' => ShadowStageOutcome.created,
            'reused' => ShadowStageOutcome.reused,
            _ =>
              throw const FormatException('Recibo de cópia em sombra inválido'),
          };
        },
      );

  /// Verifies all native shadow pages against the validated Flutter records.
  /// Returns only counts (null means there was no staged source).
  static Future<ShadowHistoryCheck?> verifyCurrentHistory() => _withSnapshot(
        noSource: null,
        operation: (snapshot) async {
          final rowCount = snapshot.rows.length;
          if (rowCount > _maxHistoryRows) throw _unsupportedHistory();
          final rows = <List<Object>>[];
          final ordered = snapshot.rows.toList()
            ..sort((a, b) => HistoryIndex.compareOrder(
                  a.record.dateISO,
                  a.sourceIndex,
                  b.record.dateISO,
                  b.sourceIndex,
                ));
          var idBytes = 0;
          for (final entry in ordered) {
            final record = entry.record;
            final bytes = utf8.encode(record.id);
            idBytes += bytes.length;
            if (bytes.length > _maxIdBytes ||
                idBytes > _maxTotalIdBytes ||
                utf8.decode(bytes) != record.id ||
                record.id.contains('\x00')) {
              throw _unsupportedHistory();
            }
            rows.add([
              entry.sourceIndex,
              record.dateISO,
              record.id,
              record.totalReps
            ]);
          }
          final receipt = await channel.invokeMapMethod<String, Object?>(
            'verifyHistory',
            {'snapshot': _wireSnapshot(snapshot), 'rows': rows},
          );
          _verifyReceipt(snapshot, receipt);

          const size = HistoryIndex.pageSize;
          final pageCount = (rowCount + size - 1) ~/ size;
          if (receipt?['rowCount'] != rowCount ||
              receipt?['pageCount'] != pageCount) {
            throw const FormatException(
                'As páginas do histórico não conferiram');
          }
          return (rowCount: rowCount, pageCount: pageCount);
        },
      );

  static FormatException _unsupportedHistory() => const FormatException(
      'O histórico excede os limites da análise em sombra');

  static Map<String, Object> _wireSnapshot(ValidatedMigrationSource snapshot) =>
      {
        'sourceVersion': snapshot.sourceVersion,
        'fingerprint': snapshot.fingerprint,
        'original': snapshot.original,
      };

  static void _verifyReceipt(
    ValidatedMigrationSource snapshot,
    Map<String, Object?>? receipt,
  ) {
    if (receipt == null ||
        receipt['fingerprint'] != snapshot.fingerprint ||
        receipt['sourceVersion'] != snapshot.sourceVersion ||
        receipt['valueCount'] != snapshot.original.length) {
      throw const FormatException('A cópia em sombra não conferiu');
    }
  }

  static Future<T> _withSnapshot<T>({
    required T noSource,
    required Future<T> Function(ValidatedMigrationSource) operation,
  }) async {
    if (!supported) throw StateError('Shadow staging is unavailable');
    if (_staging) throw StateError('Shadow staging is already in progress');
    _staging = true;
    try {
      final snapshot = await SqliteMigrationSource.capture();
      if (snapshot.original.isEmpty) return noSource;
      final bytes = snapshot.original.values.fold<int>(
        0,
        (sum, value) => sum + value.length,
      );
      if (bytes > maxBytes) {
        throw const FormatException(
            'O snapshot excede o limite de cópia em sombra');
      }

      // Both reads wait for queued app writes. Do not freeze workouts during
      // native I/O; a new source invalidates the receipt, never promotes it.
      await SqliteMigrationSource.verifyStillCurrent(snapshot);
      final receipt = await operation(snapshot);
      await SqliteMigrationSource.verifyStillCurrent(snapshot);
      return receipt;
    } finally {
      _staging = false;
    }
  }
}
