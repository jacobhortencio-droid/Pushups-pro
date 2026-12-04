import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/workout_models.dart';

class StorageService {
  static const _settingsKey = 'flexoes_pro_settings_v1';
  static const _routinesKey = 'flexoes_pro_routines_v1';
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

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<List<PushUpRoutine>> loadRoutines() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_routinesKey);
    if (raw == null) return List<PushUpRoutine>.from(kDefaultRoutines);
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final routines = list
          .map((e) => PushUpRoutine.fromJson(e as Map<String, dynamic>))
          .toList();
      return routines.isEmpty
          ? List<PushUpRoutine>.from(kDefaultRoutines)
          : routines;
    } catch (_) {
      return List<PushUpRoutine>.from(kDefaultRoutines);
    }
  }

  Future<void> saveRoutines(List<PushUpRoutine> routines) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _routinesKey, jsonEncode(routines.map((e) => e.toJson()).toList()));
  }

  Future<List<WorkoutRecord>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => WorkoutRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHistory(List<WorkoutRecord> history) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _historyKey, jsonEncode(history.map((e) => e.toJson()).toList()));
  }

  Future<Map<String, bool>> loadNatalDone() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_natalDoneKey);
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((k, v) => MapEntry(k, v == true));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveNatalDone(Map<String, bool> natalDone) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_natalDoneKey, jsonEncode(natalDone));
  }

  Future<GamificationState> loadGamification() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_gamificationKey);
    if (raw == null) return GamificationState();
    try {
      return GamificationState.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return GamificationState();
    }
  }

  Future<void> saveGamification(GamificationState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_gamificationKey, jsonEncode(state.toJson()));
  }

  String buildCsv(List<WorkoutRecord> history) {
    final buffer = StringBuffer(
        'Data,Rotina,Total Flexoes,Series,Duracao (s),Parte do Corpo\n');
    for (final h in history) {
      final safeName = h.routineName.replaceAll('"', '""');
      buffer.writeln(
          '${h.dateISO},"$safeName",${h.totalReps},"${h.setsCompleted.join('+')}",${h.durationSec},${h.bodyPart}');
    }
    return buffer.toString();
  }
}
