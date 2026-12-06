import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout_models.dart';
import '../models/foundation_plan.dart';
import '../models/routine_limits.dart';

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

class StorageService {
  static const _settingsKey = 'flexoes_pro_settings_v1';
  static const _routinesKey = 'flexoes_pro_routines_v1';
  static const _trainingStateKey = 'flexoes_pro_training_state_v2';
  static const _historyKey = 'flexoes_pro_history_v1';
  static const _natalDoneKey = 'flexoes_pro_natal_v1';
  static const _gamificationKey = 'flexoes_pro_gamification_v1';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> _preferenceWrites = Future<void>.value();

  // Encode before awaiting: settings and routines are mutable in the UI.
  // Writes and cache reload on failure are serialized, with last intent winning.
  Future<void> _writePreference(String key, String snapshot) {
    final write = _preferenceWrites.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      try {
        if (!await prefs.setString(key, snapshot)) {
          throw StateError('Não foi possível guardar preferências');
        }
      } on Object {
        try {
          await prefs.reload();
        } on Object {
          // The caller presents the retry; do not mask the original error.
        }
        rethrow;
      }
    });
    _preferenceWrites =
        write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Future<void> saveSettings(AppSettings settings) =>
      _writePreference(_settingsKey, jsonEncode(settings.toJson()));

  Future<List<PushUpRoutine>> loadRoutines() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_routinesKey);
    if (raw == null) return List<PushUpRoutine>.from(kDefaultRoutines);
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final routines = list
          .map((e) => PushUpRoutine.fromJson(e as Map<String, dynamic>))
          .map((r) {
        final rest = r.id == 'free' && !r.isCustom
            ? 0
            : r.restSeconds.clamp(0, RoutineLimits.maxRestSeconds).toInt();
        if (r.restSeconds == rest) {
          return r;
        }
        // Existing custom routines previously allowed a pause outside the
        // draft format. Keep their ID and series rather than dropping them.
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
      return routines.isEmpty
          ? List<PushUpRoutine>.from(kDefaultRoutines)
          : routines;
    } catch (_) {
      return List<PushUpRoutine>.from(kDefaultRoutines);
    }
  }

  Future<void> saveRoutines(List<PushUpRoutine> routines) => _writePreference(
        _routinesKey,
        jsonEncode(routines.map((e) => e.toJson()).toList()),
      );

  Future<TrainingState> loadTrainingState() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_trainingStateKey);
    if (saved != null) {
      // An unreadable current snapshot must not silently become empty and
      // later overwrite the only copy. Let the shell show a retry state.
      final root = jsonDecode(saved) as Map<String, dynamic>;
      if (root['version'] != 2) {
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
            .map((entry) =>
                WorkoutRecord.fromJson(entry as Map<String, dynamic>))
            .toList(),
        natalDone: _decodeNatal(root['natalDone']),
        gamification: GamificationState.fromJson(
          root['gamification'] as Map<String, dynamic>,
        ),
        legacyRecoveryNeeded: root['legacyRecoveryNeeded'] == true,
      );
    }

    final history = <WorkoutRecord>[];
    var natalDone = <String, bool>{};
    var gamification = GamificationState();
    var recoveryNeeded = false;
    final oldHistory = prefs.getString(_historyKey);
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
    final oldNatal = prefs.getString(_natalDoneKey);
    if (oldNatal != null) {
      try {
        natalDone = _decodeNatal(jsonDecode(oldNatal));
      } on Object {
        recoveryNeeded = true;
      }
    }
    final oldGamification = prefs.getString(_gamificationKey);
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

  Map<String, bool> _decodeNatal(Object? value) =>
      (value as Map<String, dynamic>).map((k, v) => MapEntry(k, v as bool));

  Future<void> saveTrainingState(TrainingState state) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode({
      'version': 2,
      'history': state.history.map((r) => r.toJson()).toList(),
      'natalDone': state.natalDone,
      'gamification': state.gamification.toJson(),
      'legacyRecoveryNeeded': state.legacyRecoveryNeeded,
      'draftGeneration': state.draftGeneration,
      if (state.foundation != null) 'foundation': state.foundation!.toJson(),
    });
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
  }

  /// Once an explicit clear is confirmed, remove older copies too. Never
  /// remove a damaged legacy snapshot as a side effect of migrating it.
  Future<void> clearLegacyTrainingState() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [_historyKey, _natalDoneKey, _gamificationKey]) {
      try {
        if (prefs.containsKey(key) && !await prefs.remove(key)) {
          throw StateError(
              'Não foi possível eliminar uma cópia de recuperação');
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
  }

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
