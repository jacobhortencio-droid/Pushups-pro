import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/foundation_plan.dart';
import '../models/workout_draft.dart';
import '../models/workout_models.dart';
import 'storage_service.dart';
import 'training_storage_queue.dart';
import 'workout_draft_store.dart';

enum MigrationSourceFailure {
  unexpectedKey,
  invalidValue,
  recoveryRequired,
  futureDraftGeneration,
  sourceChanged,
  sourceTooLarge,
}

/// Diagnostic codes only. Parser exceptions can include private source text;
/// neither the raw values nor their contents belong in this exception.
class MigrationSourceException implements Exception {
  const MigrationSourceException(this.reason, {this.sourceKey});

  final MigrationSourceFailure reason;
  final String? sourceKey;

  @override
  String toString() => 'MigrationSourceException(${reason.name})';
}

enum MigrationDraftDisposition {
  absent,
  resumable,
  pendingCommit,
  alreadyCommitted,
  retired,
}

/// A validated, immutable view to stage in a shadow store, not an activation.
/// The ordinal identifies the source row. A legacy workout ID is deliberately
/// not unique: distinct old sessions can have the same millisecond-based ID.
class ValidatedMigrationSource {
  ValidatedMigrationSource._(
    this._state,
    this.sourceVersion,
    this.fingerprint,
    Map<String, Uint8List> original,
    this.draftDisposition,
    this.eligibleDraft,
  )   : original = Map.unmodifiable(original),
        rows = List.unmodifiable(
          _state.history.indexed.map(
            (entry) => (
              sourceIndex: entry.$1,
              record: _freezeRecord(entry.$2),
            ),
          ),
        ),
        natalDone = Map.unmodifiable(_state.natalDone);

  final TrainingState _state;
  final int sourceVersion;
  final String fingerprint;
  final Map<String, Uint8List> original;
  final List<({int sourceIndex, WorkoutRecord record})> rows;
  final Map<String, bool> natalDone;
  final MigrationDraftDisposition draftDisposition;

  /// Only a resumable draft or an uncommitted finishing draft is exposed.
  /// Migration must not replay it; a later app startup may offer recovery.
  final WorkoutDraft? eligibleDraft;

  int get draftGeneration => _state.draftGeneration;
  FoundationEnrollment? get foundation => _state.foundation;
  GamificationState get gamification =>
      GamificationState.fromJson(_state.gamification.toJson());

  static WorkoutRecord _freezeRecord(WorkoutRecord record) => WorkoutRecord(
        id: record.id,
        dateISO: record.dateISO,
        routineName: record.routineName,
        setsCompleted: List.unmodifiable(record.setsCompleted),
        totalReps: record.totalReps,
        durationSec: record.durationSec,
        bodyPart: record.bodyPart,
        attribution: record.attribution,
      );
}

/// Reads the legacy preferences without setting, clearing or initializing any
/// migration marker. Only these training keys can enter the shadow store.
abstract final class SqliteMigrationSource {
  static const training = 'flexoes_pro_training_state_v2';
  static const history = 'flexoes_pro_history_v1';
  static const natal = 'flexoes_pro_natal_v1';
  static const gamification = 'flexoes_pro_gamification_v1';
  static const draft = SharedPreferencesWorkoutDraftStore.key;
  static const maxOriginalBytes = 32 * 1024 * 1024;
  static const sourceKeys = {training, history, natal, gamification, draft};

  static Future<ValidatedMigrationSource> capture() async {
    final raw = await TrainingStorageQueue.run(() async {
      final prefs = await SharedPreferences.getInstance();
      // Wait for earlier app writes. Copy the platform read without yielding
      // between keys, then release the queue before validation/native I/O.
      await prefs.reload();
      return {
        for (final key in sourceKeys)
          if (prefs.containsKey(key)) key: prefs.get(key),
      };
    });
    return validate(raw);
  }

  /// A stale or newly-invalid source cannot silently replace staged data.
  /// Reads are ordered with in-process writes but there is no activation or
  /// exclusive lock spanning the native copy.
  static Future<void> verifyStillCurrent(
      ValidatedMigrationSource expected) async {
    final observed = await capture();
    if (observed.fingerprint != expected.fingerprint) {
      throw const MigrationSourceException(
          MigrationSourceFailure.sourceChanged);
    }
  }

  static ValidatedMigrationSource validate(
    Map<String, Object?> raw, {
    int byteLimit = maxOriginalBytes,
  }) {
    RangeError.checkValueInInterval(
        byteLimit, 0, maxOriginalBytes, 'byteLimit');
    if (raw.keys.any((key) => !sourceKeys.contains(key))) {
      throw const MigrationSourceException(
          MigrationSourceFailure.unexpectedKey);
    }

    final values = <String, String>{};
    var remaining = byteLimit;
    for (final key in (raw.keys.toList()..sort())) {
      final value = raw[key];
      if (value is! String) _invalid(key);
      remaining -= _boundedUtf8Length(key, value, remaining);
      values[key] = value;
    }
    // Check the complete budget before allocating any UTF-8 copies or
    // decoding JSON. The encoder returns its own buffer; do not copy it again.
    final encoded = {
      for (final entry in values.entries)
        entry.key:
            const Utf8Encoder().convert(entry.value).asUnmodifiableView(),
    };

    final saved = values[training];
    final oldHistory = values[history];
    final oldNatal = values[natal];
    final oldGamification = values[gamification];

    // Validate the fallback too, without merging it into authoritative v2.
    // An unreadable old recovery copy requires a reviewed recovery policy.
    if (oldHistory != null) {
      _withSource(history, () {
        _checkHistory(jsonDecode(oldHistory), verifyRecord: saved != null);
      });
    }
    if (oldNatal != null) {
      _withSource(natal, () => _checkNatal(jsonDecode(oldNatal)));
    }
    if (oldGamification != null) {
      _withSource(
          gamification, () => _checkGamification(jsonDecode(oldGamification)));
    }
    final state = saved == null
        ? StorageService.decodeTrainingState(
            oldHistory: oldHistory,
            oldNatal: oldNatal,
            oldGamification: oldGamification,
          )
        : _withSource(training, () {
            final decoded = jsonDecode(saved);
            if (decoded is! Map<String, dynamic> ||
                decoded['version'] is! int ||
                decoded['version'] != 2 ||
                (decoded.containsKey('legacyRecoveryNeeded') &&
                    decoded['legacyRecoveryNeeded'] is! bool)) {
              _invalid(training);
            }
            if (decoded['legacyRecoveryNeeded'] == true) {
              throw const MigrationSourceException(
                MigrationSourceFailure.recoveryRequired,
                sourceKey: training,
              );
            }
            _checkHistory(decoded['history']);
            _checkNatal(decoded['natalDone']);
            _checkGamification(decoded['gamification']);
            return StorageService.decodeCurrentTrainingDocument(decoded);
          });

    if (state.legacyRecoveryNeeded) {
      throw const MigrationSourceException(
          MigrationSourceFailure.recoveryRequired);
    }

    final storedDraft = values[draft];
    final checkpoint = storedDraft == null
        ? null
        : _withSource(draft, () => WorkoutDraft.decode(storedDraft));
    final MigrationDraftDisposition disposition;
    WorkoutDraft? eligible;
    if (checkpoint == null) {
      disposition = MigrationDraftDisposition.absent;
    } else if (checkpoint.generation < state.draftGeneration) {
      disposition = MigrationDraftDisposition.retired;
    } else if (checkpoint.generation > state.draftGeneration) {
      throw const MigrationSourceException(
        MigrationSourceFailure.futureDraftGeneration,
        sourceKey: draft,
      );
    } else if (state.history.any((row) => row.id == checkpoint.sessionId)) {
      disposition = MigrationDraftDisposition.alreadyCommitted;
    } else {
      disposition = checkpoint.finishing
          ? MigrationDraftDisposition.pendingCommit
          : MigrationDraftDisposition.resumable;
      eligible = checkpoint;
    }
    return ValidatedMigrationSource._(
      state,
      saved == null ? 1 : 2,
      _fingerprint(encoded),
      encoded,
      disposition,
      eligible,
    );
  }

  static T _withSource<T>(String key, T Function() operation) {
    try {
      return operation();
    } on MigrationSourceException {
      rethrow;
    } on Object {
      _invalid(key);
    }
  }

  // App bootstrap can tolerate missing legacy fields, numeric coercion and
  // skipped rows. Migration checks for loss before applying that same codec.
  static void _checkHistory(Object? value, {bool verifyRecord = false}) {
    if (value is! List) throw const FormatException('Histórico inválido');
    for (final row in value) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Sessão inválida');
      }
      final id = row['id'];
      final name = row['routineName'];
      final date = row['dateISO'];
      final sets = row['setsCompleted'];
      final total = row['totalReps'];
      final duration = row['durationSec'];
      if (id is! String ||
          id.isEmpty ||
          name is! String ||
          name.isEmpty ||
          date is! String ||
          WorkoutAttribution.parseDay(date) == null ||
          sets is! List ||
          sets.any((set) => set is! int || set <= 0) ||
          total is! int ||
          total <= 0 ||
          (duration != null && (duration is! int || duration < 0))) {
        throw const FormatException('Sessão inválida');
      }
      // Historical totals do not always match the set list; keep both values.
      if (verifyRecord) WorkoutRecord.fromJson(row);
    }
  }

  static void _checkNatal(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.values.any((value) => value is! bool)) {
      throw const FormatException('Dados de desafio inválidos');
    }
  }

  static void _checkGamification(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Dados de progresso inválidos');
    }
    for (final key in ['xp', 'streak']) {
      final number = value[key];
      if (number != null && (number is! int || number < 0)) {
        throw const FormatException('Dados de progresso inválidos');
      }
    }
    final date = value['lastActivityDate'];
    if (date != null &&
        (date is! String || WorkoutAttribution.parseDay(date) == null)) {
      throw const FormatException('Dados de progresso inválidos');
    }
    for (final key in ['completedPlanIds', 'completedChallengeIds']) {
      final ids = value[key];
      if (ids != null && (ids is! List || ids.any((id) => id is! String))) {
        throw const FormatException('Dados de progresso inválidos');
      }
    }
  }

  static int _boundedUtf8Length(String key, String value, int available) {
    // Even a surrogate pair needs at least one output byte per UTF-16 unit.
    if (value.length > available) _tooLarge();
    var bytes = 0;
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit < 0x80) {
        bytes++;
      } else if (unit < 0x800) {
        bytes += 2;
      } else if (unit < 0xd800 || unit > 0xdfff) {
        bytes += 3;
      } else {
        if (unit > 0xdbff || ++i == value.length) _invalid(key);
        final low = value.codeUnitAt(i);
        if (low < 0xdc00 || low > 0xdfff) _invalid(key);
        bytes += 4;
      }
      if (bytes > available) _tooLarge();
    }
    return bytes;
  }

  static Never _tooLarge() => throw const MigrationSourceException(
      MigrationSourceFailure.sourceTooLarge);

  static Never _invalid(String key) => throw MigrationSourceException(
        MigrationSourceFailure.invalidValue,
        sourceKey: key,
      );

  static String _fingerprint(Map<String, Uint8List> blobs) {
    // Same framing as the shadow SQL experiment (sorted ASCII key + NUL,
    // unsigned 64-bit big-endian length, exact stored UTF-8).
    final output = _DigestSink();
    final bytes = sha256.startChunkedConversion(output);
    for (final entry in blobs.entries) {
      bytes.add(ascii.encode('${entry.key}\x00'));
      bytes.add(
          (ByteData(8)..setUint64(0, entry.value.length)).buffer.asUint8List());
      bytes.add(entry.value);
    }
    bytes.close();
    return output.digest.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  late final Digest digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
