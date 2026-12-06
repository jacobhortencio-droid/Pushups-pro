import 'dart:convert';

import 'workout_models.dart';
import 'routine_limits.dart';

/// A local checkpoint, not a history entry. Versioning is independent of app
/// versions so an incompatible checkpoint is never silently restored.
class WorkoutDraft {
  static const version = 2;
  static const maxElapsedSeconds = 366 * 24 * 3600;
  static const maxRestMs = RoutineLimits.maxRestSeconds * 1000;

  WorkoutDraft({
    required this.sessionId,
    required PushUpRoutine routine,
    required List<int> completedSets,
    required this.currentReps,
    required this.elapsedSeconds,
    required this.savedAt,
    required this.restMs,
    required this.finishing,
    this.generation = 0,
    this.attribution,
    String? legacyDay,
  })  : routine = routine.frozen(),
        legacyDay = attribution == null
            ? (legacyDay ?? WorkoutAttribution.dayOf(savedAt.toUtc()))
            : null,
        completedSets = List.unmodifiable(completedSets);

  final String sessionId;
  final PushUpRoutine routine;
  final List<int> completedSets;
  final int currentReps;
  final int elapsedSeconds;
  final DateTime savedAt;
  final int restMs;
  final bool finishing;
  final int generation;
  final WorkoutAttribution? attribution;

  /// Old checkpoints had no start date or settings. Preserve their known UTC
  /// checkpoint day, without inventing original attribution or an offset.
  final String? legacyDay;
  String get dateISO => attribution?.localDay ?? legacyDay!;

  List<int> get resultSets => List.unmodifiable([
        ...completedSets,
        if (currentReps > 0) currentReps,
      ]);

  int get totalReps =>
      completedSets.fold(currentReps, (sum, reps) => sum + reps);

  static String fingerprint(PushUpRoutine routine) => jsonEncode([
        routine.id,
        routine.sets,
        routine.natalKey,
        if (routine.setRestSeconds != null) routine.setRestSeconds,
      ]);

  int remainingRestAt(DateTime now) {
    final elapsed = now.difference(savedAt).inMilliseconds;
    return (restMs - (elapsed < 0 ? 0 : elapsed)).clamp(0, maxRestMs).toInt();
  }

  String encode() => jsonEncode({
        'version': version,
        'sessionId': sessionId,
        'generation': generation,
        if (attribution != null) 'attribution': attribution!.toJson(),
        if (legacyDay != null) 'legacyDay': legacyDay,
        'routine': {...routine.toJson(), 'natalKey': routine.natalKey},
        'fingerprint': fingerprint(routine),
        'completedSets': completedSets,
        'currentReps': currentReps,
        'elapsedSeconds': elapsedSeconds,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'restMs': restMs,
        'finishing': finishing,
      });

  static WorkoutDraft decode(String raw) {
    if (raw.length > 64000) {
      throw const FormatException('Rascunho muito grande');
    }
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        (data['version'] != 1 && data['version'] != version)) {
      throw const FormatException('Versão de rascunho incompatível');
    }
    final legacy = data['version'] == 1;
    final generation = legacy ? 0 : data['generation'];
    final routineData = data['routine'];
    final sessionId = data['sessionId'];
    final savedAt = data['savedAt'];
    final currentReps = data['currentReps'];
    final elapsedSeconds = data['elapsedSeconds'];
    final restMs = data['restMs'];
    final finishing = data['finishing'];
    if (generation is! int ||
        generation < 0 ||
        routineData is! Map<String, dynamic> ||
        sessionId is! String ||
        !RegExp(r'^wk_[0-9a-f]{32}$').hasMatch(sessionId) ||
        savedAt is! String ||
        currentReps is! int ||
        currentReps < 0 ||
        currentReps > RoutineLimits.maxRepsPerSet ||
        elapsedSeconds is! int ||
        elapsedSeconds < 0 ||
        elapsedSeconds > maxElapsedSeconds ||
        restMs is! int ||
        restMs < 0 ||
        restMs > maxRestMs ||
        finishing is! bool ||
        (finishing && restMs != 0)) {
      throw const FormatException('Estado do rascunho inválido');
    }
    final wallTime = DateTime.tryParse(savedAt);
    if (wallTime == null || !wallTime.isUtc) {
      throw const FormatException('Data do rascunho inválida');
    }
    final id = routineData['id'];
    final name = routineData['name'];
    final description = routineData['description'];
    final rest = routineData['restSeconds'];
    final isCustom = routineData['isCustom'];
    final natalKey = routineData['natalKey'];
    final archived = routineData['archived'];
    if (id is! String ||
        id.isEmpty ||
        id.length > 256 ||
        name is! String ||
        name.isEmpty ||
        name.length > RoutineLimits.maxNameLength ||
        description is! String ||
        description.length > RoutineLimits.maxDescriptionLength ||
        rest is! int ||
        rest < 0 ||
        rest > maxRestMs ~/ 1000 ||
        isCustom is! bool ||
        (archived != null && archived is! bool) ||
        (natalKey != null && (natalKey is! String || natalKey.length > 256))) {
      throw const FormatException('Rotina do rascunho inválida');
    }
    final sets = _decodeSets(routineData['sets']);
    final completed = _decodeSets(data['completedSets']);
    if ((sets.isNotEmpty && completed.length >= sets.length) ||
        (sets.isNotEmpty && currentReps > sets[completed.length]) ||
        (!finishing &&
            sets.isNotEmpty &&
            currentReps == sets[completed.length]) ||
        (currentReps == 0 && completed.isEmpty)) {
      throw const FormatException('Séries do rascunho inválidas');
    }
    for (var i = 0; i < completed.length && i < sets.length; i++) {
      if (completed[i] > sets[i]) {
        throw const FormatException('Série do rascunho fora da meta');
      }
    }
    final routine = PushUpRoutine(
      id: id,
      name: name,
      sets: sets,
      restSeconds: rest,
      description: description,
      isCustom: isCustom,
      natalKey: natalKey as String?,
      archived: archived == true,
      setRestSeconds: PushUpRoutine.decodeSetRest(
          routineData['setRestSeconds'], sets.length),
    );
    if (data['fingerprint'] != fingerprint(routine)) {
      throw const FormatException('Rotina do rascunho não corresponde');
    }
    final rawAttribution = data['attribution'];
    final rawLegacyDay = data['legacyDay'];
    WorkoutAttribution? attribution;
    String? legacyDay;
    if (legacy) {
      legacyDay = WorkoutAttribution.dayOf(wallTime);
    } else if (rawAttribution is Map<String, dynamic> &&
        rawAttribution['localDay'] is String &&
        rawLegacyDay == null) {
      attribution = WorkoutAttribution.fromJson(rawAttribution,
          expectedDay: rawAttribution['localDay'] as String);
      if (attribution.routineId != id ||
          attribution.natalKey != natalKey ||
          jsonEncode(attribution.targetSets) != jsonEncode(sets) ||
          jsonEncode(attribution.setRestSeconds) !=
              jsonEncode(routine.setRestSeconds) ||
          (rest > 0 && attribution.routineRestSeconds != rest)) {
        throw const FormatException('Metadados do rascunho inconsistentes');
      }
    } else if (rawAttribution == null &&
        rawLegacyDay is String &&
        WorkoutAttribution.parseDay(rawLegacyDay) != null) {
      legacyDay = rawLegacyDay;
    } else {
      throw const FormatException('Metadados do rascunho inválidos');
    }
    return WorkoutDraft(
      sessionId: sessionId,
      generation: generation,
      attribution: attribution,
      legacyDay: legacyDay,
      routine: routine,
      completedSets: completed,
      currentReps: currentReps,
      elapsedSeconds: elapsedSeconds,
      savedAt: wallTime,
      restMs: restMs,
      finishing: finishing,
    );
  }

  static List<int> _decodeSets(Object? data) {
    if (data is! List ||
        data.length > RoutineLimits.maxSets ||
        data.any(
            (e) => e is! int || e <= 0 || e > RoutineLimits.maxRepsPerSet)) {
      throw const FormatException('Lista de séries inválida');
    }
    return data.cast<int>();
  }
}
