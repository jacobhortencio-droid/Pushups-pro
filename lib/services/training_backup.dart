import 'dart:convert';

import '../models/routine_limits.dart';
import '../models/workout_models.dart';

/// The result of importing history. A conflict is separate from an identical
/// duplicate; both leave the existing record untouched.
class TrainingBackupMerge {
  const TrainingBackupMerge._({
    required this.history,
    required this.added,
    required this.skipped,
    required this.conflicts,
  });

  final List<WorkoutRecord> history;
  final int added;
  final int skipped;
  final int conflicts;
}

/// Versioned portable format for completed workouts only. It excludes settings,
/// live drafts, the routine catalogue, XP and challenges.
abstract final class TrainingBackup {
  static const format = 'flexoes-pro-training-history';
  static const version = 1;
  static const maxBytes = 4 * 1024 * 1024;
  static const maxRecords = 20000;

  static final _dayPattern = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final _unsupportedIdentifier = RegExp(r'[\x00-\x1f\x7f]');

  static String encode(List<WorkoutRecord> history) {
    _checkRecordCount(history.length);
    const prefix = '{"format":"$format","version":$version,"history":[';
    final out = StringBuffer(prefix);
    var bytes = prefix.length + 2; // Closing bracket and brace.
    for (var i = 0; i < history.length; i++) {
      final map = history[i].toJson();
      _readRecord(map);
      final encoded = jsonEncode(map);
      bytes += utf8.encode(encoded).length + (i == 0 ? 0 : 1);
      if (bytes > maxBytes) _tooLarge();
      if (i != 0) out.write(',');
      out.write(encoded);
    }
    out.write(']}');
    return out.toString();
  }

  static List<WorkoutRecord> decode(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      _tooLarge();
    }
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      // A parser error can contain the source string. Do not leak training
      // data through diagnostic or user-facing exceptions.
      throw const FormatException('A cópia não contém JSON válido.');
    }
    return decodeDocument(json);
  }

  /// Validates a JSON value from a caller that already enforced the byte limit
  /// and parsed the document (e.g. the shared backup-format dispatcher).
  static List<WorkoutRecord> decodeDocument(Object? json) {
    if (json is! Map<String, dynamic> || json['format'] != format) {
      throw const FormatException('O ficheiro não é uma cópia do Flexões Pro.');
    }
    final sourceVersion = json['version'];
    if (sourceVersion is! int || sourceVersion != version) {
      throw const FormatException('A versão da cópia não é compatível.');
    }
    final history = json['history'];
    if (history is! List<Object?>) _invalid();
    _checkRecordCount(history.length);
    return List<WorkoutRecord>.unmodifiable(history.map(_readRecord));
  }

  static TrainingBackupMerge merge(
    List<WorkoutRecord> current,
    List<WorkoutRecord> imported, {
    bool restoreEmptyHistory = false,
  }) {
    if (restoreEmptyHistory && current.isEmpty) {
      // A portable JSON restore onto empty history preserves its exact rows;
      // a legacy ID was never guaranteed to identify a single row.
      return TrainingBackupMerge._(
        history: List<WorkoutRecord>.unmodifiable(imported.map(_freeze)),
        added: imported.length,
        skipped: 0,
        conflicts: 0,
      );
    }

    // Keep every local entry. Some older installations could generate the
    // same millisecond-based ID twice; importing must not delete either row.
    final known = <String, Map<String, Map<String?, Set<String?>>>>{};
    final combined = <WorkoutRecord>[];

    void add(WorkoutRecord item, String signature, String? attribution) {
      known
          .putIfAbsent(item.id, () => {})
          .putIfAbsent(signature, () => {})
          .putIfAbsent(attribution, () => {})
          .add(item.attribution?.variantId);
      combined.add(_freeze(item));
    }

    for (final item in current) {
      add(item, _signature(item), _attribution(item));
    }
    var added = 0;
    var skipped = 0;
    var conflicts = 0;
    for (final item in imported) {
      final existing = known[item.id];
      final signature = _signature(item);
      final attribution = _attribution(item);
      if (existing != null) {
        final metadata = existing[signature];
        final variants = metadata?[attribution];
        final variant = item.attribution?.variantId;
        if (metadata != null &&
            (attribution == null ||
                metadata.containsKey(null) ||
                (variants != null &&
                    (variant == null ||
                        variants.contains(null) ||
                        variants.contains(variant))))) {
          skipped++;
        } else {
          conflicts++;
        }
        continue;
      }
      add(item, signature, attribution);
      added++;
    }
    // For same-day entries preserve their original order (dateISO has no
    // timestamp), with existing entries before imports. Do not reorder a
    // purely duplicate import.
    if (added > 0) {
      final indexed = combined.indexed.toList();
      indexed.sort((a, b) {
        final dateOrder = b.$2.dateISO.compareTo(a.$2.dateISO);
        return dateOrder != 0 ? dateOrder : a.$1.compareTo(b.$1);
      });
      return TrainingBackupMerge._(
        history: List<WorkoutRecord>.unmodifiable(indexed.map((e) => e.$2)),
        added: added,
        skipped: skipped,
        conflicts: conflicts,
      );
    }
    return TrainingBackupMerge._(
      history: List<WorkoutRecord>.unmodifiable(combined),
      added: added,
      skipped: skipped,
      conflicts: conflicts,
    );
  }

  static Never _invalid() =>
      throw const FormatException('A cópia contém um treino inválido.');

  static Never _tooLarge() =>
      throw const FormatException('A cópia excede o limite de 4 MiB.');

  static void _checkRecordCount(int count) {
    if (count > maxRecords) {
      throw const FormatException('A cópia contém demasiados treinos.');
    }
  }

  static String _text(Object? value, int maxLength) {
    if (value is! String || value.length > maxLength || value.trim().isEmpty) {
      _invalid();
    }
    return value;
  }

  static int _integer(Object? value, int min, int max) {
    if (value is! int || value < min || value > max) _invalid();
    return value;
  }

  static WorkoutRecord _readRecord(Object? entry) {
    if (entry is! Map<String, dynamic>) _invalid();
    final id = _text(entry['id'], 256);
    if (_unsupportedIdentifier.hasMatch(id) || id != id.trim()) _invalid();
    final day = _text(entry['dateISO'], 10);
    if (!_dayPattern.hasMatch(day)) _invalid();
    final date = DateTime.tryParse('${day}T00:00:00Z');
    if (date == null ||
        date.year < 1 ||
        !date.toIso8601String().startsWith('${day}T')) {
      _invalid();
    }
    final sets = entry['setsCompleted'];
    if (sets is! List<Object?> || sets.length > RoutineLimits.maxSets + 1) {
      _invalid();
    }
    final bodyPart = _text(entry['bodyPart'], 128);
    final attribution =
        WorkoutRecord.decodeAttribution(entry['attribution'], day, bodyPart);
    // Some legacy sessions duplicated their final set. Preserve the saved
    // total and per-set values without requiring their sum to match.
    return WorkoutRecord(
      id: id,
      dateISO: day,
      routineName: _text(entry['routineName'], 4096),
      setsCompleted: List<int>.unmodifiable(
        sets.map((value) => _integer(value, 1, RoutineLimits.maxRepsPerSet)),
      ),
      totalReps: _integer(
        entry['totalReps'],
        1,
        RoutineLimits.maxSets * RoutineLimits.maxRepsPerSet,
      ),
      durationSec: _integer(entry['durationSec'], 0, 366 * 86400),
      bodyPart: bodyPart,
      attribution: attribution,
    );
  }

  static WorkoutRecord _freeze(WorkoutRecord item) => WorkoutRecord(
        id: item.id,
        dateISO: item.dateISO,
        routineName: item.routineName,
        setsCompleted: List<int>.unmodifiable(item.setsCompleted),
        totalReps: item.totalReps,
        durationSec: item.durationSec,
        bodyPart: item.bodyPart,
        attribution: item.attribution,
      );

  static String _signature(WorkoutRecord item) => jsonEncode([
        item.dateISO,
        item.routineName,
        item.setsCompleted,
        item.totalReps,
        item.durationSec,
        item.bodyPart,
      ]);

  // Match the pre-variant metadata independently. A missing variant is
  // compatible within otherwise equal metadata; two known IDs can conflict.
  static String? _attribution(WorkoutRecord item) {
    final fields = item.attribution?.toJson();
    if (fields == null) return null;
    fields.remove('variantId');
    return jsonEncode(fields);
  }
}
