import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout_models.dart';
import '../models/foundation_plan.dart';
import '../models/routine_limits.dart';
import 'training_storage_queue.dart';

/// State that must change together when a completed workout is recorded.
class TrainingState {
  final List<WorkoutRecord> history;
  final Map<String, bool> natalDone;
  final GamificationState gamification;
  final bool legacyRecoveryNeeded;
  final int draftGeneration;
  FoundationEnrollment? foundation;

  TrainingState({
    required this.history,
    required this.natalDone,
    required this.gamification,
    this.legacyRecoveryNeeded = false,
    this.draftGeneration = 0,
    this.foundation,
  });

  TrainingState copy({int? draftGeneration}) => TrainingState(
        history: List.of(history),
        natalDone: Map.of(natalDone),
        gamification: GamificationState.fromJson(gamification.toJson()),
        legacyRecoveryNeeded: legacyRecoveryNeeded,
        draftGeneration: draftGeneration ?? this.draftGeneration,
        foundation: foundation,
      );
}

/// Only for damaged preference data, never for history or a newer format.
class PreferenceRecoveryRequired implements Exception {
  const PreferenceRecoveryRequired(this.digest);
  final String digest;
}

class StorageService {
  static const _settingsKey = 'flexoes_pro_settings_v1';
  static const _routinesKey = 'flexoes_pro_routines_v1';
  static const _preferencesBundleKey = 'flexoes_pro_preferences_bundle_v2';
  static const _preferenceQuarantineKey =
      'flexoes_pro_preferences_recovery_original';
  static const _trainingStateKey = 'flexoes_pro_training_state_v2';
  static const _historyKey = 'flexoes_pro_history_v1';
  static const _natalDoneKey = 'flexoes_pro_natal_v1';
  static const _gamificationKey = 'flexoes_pro_gamification_v1';

  static Future<void>? _preferenceWrites;

  Future<T> _queuePreferences<T>(Future<T> Function() action) {
    final result =
        (_preferenceWrites ?? Future<void>.value()).then((_) => action());
    final drain =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _preferenceWrites = drain;
    unawaited(drain.then((_) {
      if (identical(_preferenceWrites, drain)) _preferenceWrites = null;
    }));
    return result;
  }

  static String _preferenceDigest(String raw) =>
      sha256.convert(utf8.encode(raw)).toString();

  Map<String, dynamic>? _readBundle(SharedPreferences prefs) {
    final stored = prefs.getString(_preferencesBundleKey);
    if (stored == null) return null;
    Object? bundle;
    try {
      bundle = jsonDecode(stored);
    } on FormatException {
      throw PreferenceRecoveryRequired(_preferenceDigest(stored));
    }
    if (bundle is Map<String, dynamic> &&
        bundle['version'] is num &&
        (bundle['version'] as num) > 2) {
      throw const FormatException('Preferências de uma versão mais recente');
    }
    if (bundle is! Map<String, dynamic> ||
        bundle['version'] != 2 ||
        bundle['settings'] is! Map<String, dynamic> ||
        bundle['routines'] is! List) {
      throw PreferenceRecoveryRequired(_preferenceDigest(stored));
    }
    return bundle;
  }

  ({AppSettings settings, List<PushUpRoutine> routines}) _preferenceSnapshot(
    SharedPreferences prefs,
  ) {
    final bundle = _readBundle(prefs);
    try {
      return (
        settings: _readSettings(prefs, bundle),
        routines: _readRoutines(prefs, bundle),
      );
    } on Object {
      final raw = prefs.getString(_preferencesBundleKey);
      if (bundle == null || raw == null) rethrow;
      throw PreferenceRecoveryRequired(_preferenceDigest(raw));
    }
  }

  Future<({AppSettings settings, List<PushUpRoutine> routines})>
      loadPreferenceSnapshot() => _queuePreferences(() async {
            final prefs = await SharedPreferences.getInstance();
            return _preferenceSnapshot(prefs);
          });

  /// Saves the original bytes before replacing a known damaged v2 copy.
  /// A changed snapshot, newer format or existing distinct original is left alone.
  Future<bool> recoverPreferences(String expectedDigest) =>
      _queuePreferences(() async {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_preferencesBundleKey);
        if (raw == null || _preferenceDigest(raw) != expectedDigest)
          return false;

        try {
          _preferenceSnapshot(prefs);
          return false;
        } on PreferenceRecoveryRequired {
          // The same damaged snapshot is still present.
        }
        final existing = prefs.getString(_preferenceQuarantineKey);
        if (existing != null && existing != raw) return false;
        final repaired = jsonEncode({
          'version': 2,
          'settings': _readSettings(prefs, null).toJson(),
          'routines': _encodeRoutines(_readRoutines(prefs, null)),
        });
        if (existing == null) {
          await _writePreference(prefs, _preferenceQuarantineKey, raw);
        }
        await _writePreference(prefs, _preferencesBundleKey, repaired);
        return true;
      });

  Future<AppSettings> loadSettings() => _queuePreferences(() async {
        final prefs = await SharedPreferences.getInstance();
        return _readSettings(prefs, _readBundle(prefs));
      });

  AppSettings _readSettings(
    SharedPreferences prefs,
    Map<String, dynamic>? bundle,
  ) {
    if (bundle != null) return AppSettings.fromJson(bundle['settings']);
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return AppSettings();
    }
  }

  Future<List<PushUpRoutine>> loadRoutines() => _queuePreferences(() async {
        final prefs = await SharedPreferences.getInstance();
        return _readRoutines(prefs, _readBundle(prefs));
      });

  List<PushUpRoutine> _readRoutines(
    SharedPreferences prefs,
    Map<String, dynamic>? bundle,
  ) {
    if (bundle != null) return _decodeRoutines(bundle['routines']);
    final raw = prefs.getString(_routinesKey);
    if (raw == null) return List.of(kDefaultRoutines);
    try {
      return _decodeRoutines(jsonDecode(raw));
    } on Object {
      return List.of(kDefaultRoutines);
    }
  }

  List<PushUpRoutine> _decodeRoutines(Object? decoded) {
    final routines = (decoded as List)
        .map((e) => PushUpRoutine.fromJson(e as Map<String, dynamic>))
        .map((r) {
      final rest = r.id == 'free' && !r.isCustom
          ? 0
          : r.restSeconds.clamp(0, RoutineLimits.maxRestSeconds).toInt();
      if (r.restSeconds == rest) return r;
      return PushUpRoutine(
        id: r.id,
        name: r.name,
        sets: List.unmodifiable(r.sets),
        restSeconds: rest,
        description: r.description,
        isCustom: r.isCustom,
        natalKey: r.natalKey,
        archived: r.archived,
        setRestSeconds: r.setRestSeconds,
      );
    }).toList();
    return routines.isEmpty ? List.of(kDefaultRoutines) : routines;
  }

  List<Map<String, dynamic>> _encodeRoutines(List<PushUpRoutine> routines) =>
      routines.map((routine) => routine.toJson()).toList();

  Future<void> _writePreference(
    SharedPreferences prefs,
    String key,
    String encoded,
  ) async {
    try {
      if (!await prefs.setString(key, encoded)) {
        throw StateError('Não foi possível guardar preferências');
      }
    } on Object {
      try {
        await prefs.reload();
        if (prefs.getString(key) == encoded) return;
      } on Object {
        // Preserve the reported write failure.
      }
      rethrow;
    }
  }

  Future<void> _updatePreference(String key, String field, Object snapshot) =>
      _queuePreferences(() async {
        final prefs = await SharedPreferences.getInstance();
        final bundle = _readBundle(prefs);
        if (bundle == null) {
          await _writePreference(prefs, key, jsonEncode(snapshot));
        } else {
          await _writePreference(
            prefs,
            _preferencesBundleKey,
            jsonEncode({...bundle, field: snapshot}),
          );
        }
      });

  Future<void> saveSettings(AppSettings settings) =>
      _updatePreference(_settingsKey, 'settings', settings.toJson());

  Future<void> saveRoutines(List<PushUpRoutine> routines) => _updatePreference(
        _routinesKey,
        'routines',
        _encodeRoutines(routines.map((r) => r.frozen()).toList()),
      );

  /// Compare and apply only what the person approved. One persistent write
  /// commits both sections or neither; the old local keys remain recoverable.
  Future<bool> savePortablePreferences({
    required AppSettings expectedSettings,
    required List<PushUpRoutine> expectedRoutines,
    AppSettings? settings,
    List<PushUpRoutine>? routines,
  }) {
    final expectedSettingsJson = jsonEncode(expectedSettings.toJson());
    final expectedRoutinesJson = jsonEncode(_encodeRoutines(expectedRoutines));
    final importedSettings = settings?.toJson();
    final importedRoutines = routines == null
        ? null
        : _encodeRoutines(routines.map((r) => r.frozen()).toList());
    return _queuePreferences(() async {
      final prefs = await SharedPreferences.getInstance();
      final bundle = _readBundle(prefs);
      final currentSettings = _readSettings(prefs, bundle).toJson();
      final currentRoutines = _encodeRoutines(_readRoutines(prefs, bundle));
      if (jsonEncode(currentSettings) != expectedSettingsJson ||
          jsonEncode(currentRoutines) != expectedRoutinesJson) {
        return false;
      }
      await _writePreference(
        prefs,
        _preferencesBundleKey,
        jsonEncode({
          'version': 2,
          'settings': importedSettings ?? currentSettings,
          'routines': importedRoutines ?? currentRoutines,
        }),
      );
      return true;
    });
  }

  Future<TrainingState> loadTrainingState() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_trainingStateKey);
    if (saved != null) return decodeTrainingState(saved: saved);
    return decodeTrainingState(
      oldHistory: prefs.getString(_historyKey),
      oldNatal: prefs.getString(_natalDoneKey),
      oldGamification: prefs.getString(_gamificationKey),
    );
  }

  /// Shared domain decoder for app boot and read-only migration verification.
  /// App boot may show a partially recoverable legacy snapshot; migration
  /// must additionally reject [TrainingState.legacyRecoveryNeeded].
  static TrainingState decodeTrainingState({
    String? saved,
    String? oldHistory,
    String? oldNatal,
    String? oldGamification,
  }) {
    if (saved != null) return decodeCurrentTrainingDocument(jsonDecode(saved));

    final history = <WorkoutRecord>[];
    var natalDone = <String, bool>{};
    var gamification = GamificationState();
    var recoveryNeeded = false;
    if (oldHistory != null) {
      try {
        for (final item in jsonDecode(oldHistory) as List<dynamic>) {
          try {
            history.add(WorkoutRecord.fromJson(item as Map<String, dynamic>));
          } on Object {
            recoveryNeeded = true;
          }
        }
      } on Object {
        recoveryNeeded = true;
      }
    }
    if (oldNatal != null) {
      try {
        natalDone = _decodeNatal(jsonDecode(oldNatal));
      } on Object {
        recoveryNeeded = true;
      }
    }
    if (oldGamification != null) {
      try {
        gamification = GamificationState.fromJson(
          jsonDecode(oldGamification) as Map<String, dynamic>,
        );
      } on Object {
        recoveryNeeded = true;
      }
    }
    return TrainingState(
      history: history,
      natalDone: natalDone,
      gamification: gamification,
      legacyRecoveryNeeded: recoveryNeeded,
    );
  }

  static TrainingState decodeCurrentTrainingDocument(Object? root) {
    // An unreadable current snapshot must not silently become empty and
    // later overwrite the only copy. Let the shell show a retry state.
    if (root is! Map<String, dynamic> || root['version'] != 2) {
      throw const FormatException('Versão de treino incompatível');
    }
    final draftGeneration = root['draftGeneration'] ?? 0;
    if (draftGeneration is! int || draftGeneration < 0) {
      throw const FormatException('Geração de rascunho inválida');
    }
    return TrainingState(
      draftGeneration: draftGeneration,
      foundation: root['foundation'] == null
          ? null
          : FoundationEnrollment.fromJson(root['foundation']),
      history: (root['history'] as List<dynamic>)
          .map(
            (entry) => WorkoutRecord.fromJson(entry as Map<String, dynamic>),
          )
          .toList(),
      natalDone: _decodeNatal(root['natalDone']),
      gamification: GamificationState.fromJson(
        root['gamification'] as Map<String, dynamic>,
      ),
      legacyRecoveryNeeded: root['legacyRecoveryNeeded'] == true,
    );
  }

  static Map<String, bool> _decodeNatal(Object? value) =>
      (value as Map<String, dynamic>).map((k, v) => MapEntry(k, v as bool));

  Future<void> saveTrainingState(TrainingState state) async {
    final encoded = jsonEncode({
      'version': 2,
      'history': state.history.map((r) => r.toJson()).toList(),
      'natalDone': state.natalDone,
      'gamification': state.gamification.toJson(),
      'legacyRecoveryNeeded': state.legacyRecoveryNeeded,
      'draftGeneration': state.draftGeneration,
      if (state.foundation != null) 'foundation': state.foundation!.toJson(),
    });
    return TrainingStorageQueue.run(() async {
      final prefs = await SharedPreferences.getInstance();
      try {
        if (!await prefs.setString(_trainingStateKey, encoded)) {
          throw StateError('Não foi possível guardar o treino');
        }
      } on Object {
        // SharedPreferences updates its cache before platform completion.
        // If the platform accepted the exact bytes but failed to acknowledge
        // them, reconcile instead of replaying against stale in-memory state.
        try {
          await prefs.reload();
          if (prefs.getString(_trainingStateKey) == encoded) return;
        } on Object {
          // The caller still has the last successfully loaded snapshot.
        }
        rethrow;
      }
    });
  }

  /// Once an explicit clear is confirmed, remove older copies too. Never
  /// remove a damaged legacy snapshot as a side effect of migrating it.
  Future<void> clearLegacyTrainingState() => TrainingStorageQueue.run(() async {
        final prefs = await SharedPreferences.getInstance();
        for (final key in [_historyKey, _natalDoneKey, _gamificationKey]) {
          try {
            if (prefs.containsKey(key) && !await prefs.remove(key)) {
              throw StateError(
                'Não foi possível eliminar uma cópia de recuperação',
              );
            }
          } on Object {
            // Failed removals also update the SharedPreferences cache first.
            // Reload so another explicit clear can retry the actual legacy key.
            try {
              await prefs.reload();
              if (!prefs.containsKey(key)) continue;
            } on Object {
              // Preserve the original cleanup error.
            }
            rethrow;
          }
        }
      });

  // CSV quoting alone does not stop a spreadsheet from treating a cell as
  // a formula. Preserve the value as text when opened in a spreadsheet.
  String _csvText(String value) {
    final leading = value.replaceFirst(RegExp(r'^[\s\uFEFF]+'), '');
    final escape = RegExp(r'^[=+@\-]').hasMatch(leading) ||
        RegExp(r'^[\t\r\n]').hasMatch(value);
    final text = escape ? "'$value" : value;
    return '"${text.replaceAll('"', '""')}"';
  }

  String buildCsv(List<WorkoutRecord> history) {
    final buffer = StringBuffer(
      'Data,Rotina,Total Flexoes,Series,Duracao (s),Parte do Corpo\n',
    );
    for (final h in history) {
      buffer.writeln(
        [
          _csvText(h.dateISO),
          _csvText(h.routineName),
          h.totalReps,
          _csvText(h.setsCompleted.join('+')),
          h.durationSec,
          _csvText(h.bodyPart),
        ].join(','),
      );
    }
    return buffer.toString();
  }
}
