import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout_draft.dart';

abstract interface class WorkoutDraftStore {
  Future<WorkoutDraft?> load();
  Future<void> save(WorkoutDraft draft);
  Future<void> clear();
}

/// Uses the same local store as the existing app. A single serialized writer
/// makes an earlier update unable to overtake a later update or explicit clear.
class SharedPreferencesWorkoutDraftStore implements WorkoutDraftStore {
  SharedPreferencesWorkoutDraftStore();

  static final instance = SharedPreferencesWorkoutDraftStore();
  static const key = 'flexoes_pro_workout_draft_v1';

  Future<void>? _tail;

  Future<void> _write(Future<bool> Function(SharedPreferences) operation) {
    final result = (_tail ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await operation(prefs)) {
        throw StateError('Não foi possível atualizar o rascunho');
      }
    });
    // Keep the queue alive after reporting a failed write to its own caller.
    final drain = result.then((_) {}, onError: (Object _, StackTrace __) {});
    _tail = drain;
    unawaited(drain.then((_) {
      if (identical(_tail, drain)) _tail = null;
    }));
    return result;
  }

  @override
  Future<WorkoutDraft?> load() async {
    await _tail;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.get(key);
    if (raw == null) return null;
    if (raw is! String) throw const FormatException('Rascunho inválido');
    return WorkoutDraft.decode(raw);
  }

  @override
  Future<void> save(WorkoutDraft draft) {
    final encoded = draft.encode();
    // Validate before replacing a previous working checkpoint.
    WorkoutDraft.decode(encoded);
    return _write((prefs) => prefs.setString(key, encoded));
  }

  @override
  Future<void> clear() => _write((prefs) => prefs.remove(key));
}
