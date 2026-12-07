import 'routine_limits.dart';

enum BodyPartTarget {
  queixo('Queixo', 'Toque com o Queixo'),
  nariz('Nariz', 'Toque com o Nariz'),
  testa('Testa', 'Toque com a Testa'),
  manual('Manual', 'Toque Manual');

  const BodyPartTarget(this.shortLabel, this.instruction);
  final String shortLabel;
  final String instruction;
}

enum SoundMode {
  beep('Som do sistema'),
  // Compatibility alias for saved preferences from older releases.
  voice('Som do sistema (modo antigo)'),
  offlineVoice('Voz em português'),
  mute('Silencioso');

  const SoundMode(this.label);
  final String label;
}

enum EffectiveCountingMode { manual, camera, mixed }

enum CountingMode {
  manual('Manual'),
  camera('Câmara');

  const CountingMode(this.label);
  final String label;
}

/// IDs are part of draft/history JSON and must not follow translated labels.
enum PushUpVariant {
  wall('wall', 'Na parede'),
  incline('incline', 'Com apoio elevado'),
  knees('knees', 'Com apoio nos joelhos'),
  floor('floor', 'Clássica no chão');

  const PushUpVariant(this.id, this.label);
  final String id;
  final String label;

  bool get supportsCamera => this == floor;

  static PushUpVariant? fromId(String? id) =>
      values.where((variant) => variant.id == id).firstOrNull;

  static String labelFor(String? id) =>
      fromId(id)?.label ??
      (id == null ? 'Sem variante registada' : 'Variante não reconhecida');
}

class AppSettings {
  BodyPartTarget bodyPart;
  CountingMode countingMode;
  int restSeconds;
  int cooldownMs;
  SoundMode soundMode;
  bool vibrate;
  bool keepScreenOn;
  bool doubleSessionNatal;

  AppSettings({
    this.bodyPart = BodyPartTarget.queixo,
    this.countingMode = CountingMode.manual,
    this.restSeconds = 60,
    this.cooldownMs = 600,
    this.soundMode = SoundMode.beep,
    this.vibrate = true,
    this.keepScreenOn = true,
    this.doubleSessionNatal = true,
  });

  Map<String, dynamic> toJson() => {
        'bodyPart': bodyPart.name,
        'countingMode': countingMode.name,
        'restSeconds': restSeconds,
        'cooldownMs': cooldownMs,
        'soundMode': soundMode.name,
        'vibrate': vibrate,
        'keepScreenOn': keepScreenOn,
        'doubleSessionNatal': doubleSessionNatal,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    int boundedInt(String key, int fallback, int minimum, int maximum) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.toInt().clamp(minimum, maximum).toInt()
          : fallback;
    }

    bool flag(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    return AppSettings(
      bodyPart: BodyPartTarget.values.firstWhere(
        (e) => e.name == json['bodyPart'],
        orElse: () => BodyPartTarget.queixo,
      ),
      countingMode: CountingMode.values.firstWhere(
        (e) => e.name == json['countingMode'],
        orElse: () => CountingMode.manual,
      ),
      restSeconds: boundedInt('restSeconds', 60, 15, 180),
      cooldownMs: boundedInt('cooldownMs', 600, 300, 1500),
      soundMode: SoundMode.values.firstWhere(
        (e) => e != SoundMode.voice && e.name == json['soundMode'],
        orElse: () => SoundMode.beep,
      ),
      vibrate: flag('vibrate', true),
      keepScreenOn: flag('keepScreenOn', true),
      doubleSessionNatal: flag('doubleSessionNatal', true),
    );
  }
}

class PushUpRoutine {
  final String id;
  final String name;
  final List<int> sets;
  final int restSeconds;
  final String description;
  final bool isCustom;
  final String? natalKey;
  final bool archived;
  final List<int?>? setRestSeconds;

  const PushUpRoutine({
    required this.id,
    required this.name,
    required this.sets,
    required this.restSeconds,
    required this.description,
    this.isCustom = false,
    this.natalKey,
    this.archived = false,
    this.setRestSeconds,
  });

  int restAfterSet(int index, int defaultRest) =>
      ((index >= 0 && index < (setRestSeconds?.length ?? 0)
                  ? setRestSeconds![index]
                  : null) ??
              (restSeconds > 0 ? restSeconds : defaultRest))
          .clamp(1, RoutineLimits.maxRestSeconds)
          .toInt();

  PushUpRoutine frozen() => PushUpRoutine(
        id: id,
        name: name,
        sets: List.unmodifiable(sets),
        restSeconds: restSeconds,
        description: description,
        isCustom: isCustom,
        natalKey: natalKey,
        archived: archived,
        setRestSeconds: setRestSeconds == null
            ? null
            : List<int?>.unmodifiable(setRestSeconds!),
      );

  static List<int?>? decodeSetRest(Object? raw, int count) {
    if (raw == null) return null;
    if (raw is! List ||
        raw.length != (count > 0 ? count - 1 : 0) ||
        raw.any((value) =>
            value != null &&
            (value is! int ||
                value < 1 ||
                value > RoutineLimits.maxRestSeconds))) {
      throw const FormatException('Pausas das séries inválidas');
    }
    return List<int?>.unmodifiable(raw.cast<int?>());
  }

  int get totalReps => sets.fold(0, (a, b) => a + b);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sets': sets,
        'restSeconds': restSeconds,
        'description': description,
        'isCustom': isCustom,
        if (archived) 'archived': true,
        if (setRestSeconds != null) 'setRestSeconds': setRestSeconds,
      };

  factory PushUpRoutine.fromJson(Map<String, dynamic> json) {
    final sets =
        (json['sets'] as List<dynamic>).map((e) => (e as num).toInt()).toList();
    return PushUpRoutine(
      id: json['id'] as String,
      name: json['name'] as String,
      sets: sets,
      restSeconds: (json['restSeconds'] as num).toInt(),
      description: json['description'] as String? ?? '',
      isCustom: json['isCustom'] as bool? ?? true,
      archived: json['archived'] == true,
      setRestSeconds: decodeSetRest(json['setRestSeconds'], sets.length),
    );
  }
}

class NatalDayPlan {
  final String day;
  final String label;
  final int total;
  final List<int> sets;
  final String note;

  const NatalDayPlan({
    required this.day,
    required this.label,
    required this.total,
    required this.sets,
    this.note = '',
  });
}

/// Attribution captured on the first accepted repetition, not at save time.
class WorkoutAttribution {
  WorkoutAttribution({
    required DateTime startedAtUtc,
    required this.localDay,
    required this.offsetMinutes,
    required this.routineId,
    required List<int> targetSets,
    required this.configuredMode,
    required this.effectiveMode,
    required this.bodyPart,
    required this.routineRestSeconds,
    List<int?>? setRestSeconds,
    this.natalKey,
    this.variantId,
  })  : startedAtUtc = startedAtUtc.toUtc(),
        targetSets = List.unmodifiable(targetSets),
        setRestSeconds =
            setRestSeconds == null ? null : List.unmodifiable(setRestSeconds);

  final DateTime startedAtUtc;
  final String localDay;
  final int offsetMinutes;
  final String routineId;
  final List<int> targetSets;
  final CountingMode configuredMode;
  final EffectiveCountingMode effectiveMode;
  final BodyPartTarget bodyPart;
  final int routineRestSeconds;
  final List<int?>? setRestSeconds;
  final String? natalKey;
  final String? variantId;

  WorkoutAttribution registerSource(CountingMode source) {
    if (effectiveMode == EffectiveCountingMode.mixed ||
        effectiveMode.name == source.name) {
      return this;
    }
    return WorkoutAttribution(
      startedAtUtc: startedAtUtc,
      localDay: localDay,
      offsetMinutes: offsetMinutes,
      routineId: routineId,
      targetSets: targetSets,
      configuredMode: configuredMode,
      effectiveMode: EffectiveCountingMode.mixed,
      bodyPart: bodyPart,
      routineRestSeconds: routineRestSeconds,
      setRestSeconds: setRestSeconds,
      natalKey: natalKey,
      variantId: variantId,
    );
  }

  static String dayOf(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static DateTime? parseDay(String day) {
    if (!_dayPattern.hasMatch(day)) return null;
    final value = DateTime.tryParse('${day}T00:00:00Z');
    return value != null && value.year >= 1 && dayOf(value) == day
        ? value
        : null;
  }

  static final _variantPattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  static final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  Map<String, dynamic> toJson() => {
        'startedAtUtc': startedAtUtc.toIso8601String(),
        'localDay': localDay,
        'offsetMinutes': offsetMinutes,
        'routineId': routineId,
        'targetSets': targetSets,
        'configuredMode': configuredMode.name,
        'effectiveMode': effectiveMode.name,
        'bodyPart': bodyPart.name,
        'routineRestSeconds': routineRestSeconds,
        if (setRestSeconds != null) 'setRestSeconds': setRestSeconds,
        if (natalKey != null) 'natalKey': natalKey,
        if (variantId != null) 'variantId': variantId,
      };

  static T _readEnum<T extends Enum>(List<T> values, Object? raw) =>
      values.firstWhere((value) => value.name == raw,
          orElse: () => throw const FormatException('Modo de treino inválido'));

  factory WorkoutAttribution.fromJson(Map<String, dynamic> json,
      {required String expectedDay}) {
    final rawStart = json['startedAtUtc'];
    final start = rawStart is String ? DateTime.tryParse(rawStart) : null;
    final day = json['localDay'];
    final offset = json['offsetMinutes'];
    final routineId = json['routineId'];
    final targets = json['targetSets'];
    final rest = json['routineRestSeconds'];
    final natalKey = json['natalKey'];
    final variant = json['variantId'];
    if (start == null ||
        !start.isUtc ||
        start.toIso8601String() != rawStart ||
        day is! String ||
        day != expectedDay ||
        parseDay(day) == null ||
        offset is! int ||
        offset < -840 ||
        offset > 840 ||
        dayOf(start.add(Duration(minutes: offset))) != day ||
        routineId is! String ||
        routineId.isEmpty ||
        routineId.length > 256 ||
        rest is! int ||
        rest < 1 ||
        rest > RoutineLimits.maxRestSeconds ||
        targets is! List ||
        targets.length > RoutineLimits.maxSets ||
        targets.any(
            (e) => e is! int || e < 1 || e > RoutineLimits.maxRepsPerSet) ||
        (variant != null &&
            (variant is! String ||
                variant.length > 32 ||
                _variantPattern.matchAsPrefix(variant)?.end !=
                    variant.length)) ||
        (natalKey != null && (natalKey is! String || natalKey.length > 256))) {
      throw const FormatException('Metadados da sessão inválidos');
    }
    return WorkoutAttribution(
      startedAtUtc: start,
      localDay: day,
      offsetMinutes: offset,
      routineId: routineId,
      targetSets: targets.cast<int>(),
      configuredMode: _readEnum(CountingMode.values, json['configuredMode']),
      effectiveMode:
          _readEnum(EffectiveCountingMode.values, json['effectiveMode']),
      bodyPart: _readEnum(BodyPartTarget.values, json['bodyPart']),
      routineRestSeconds: rest,
      setRestSeconds:
          PushUpRoutine.decodeSetRest(json['setRestSeconds'], targets.length),
      natalKey: natalKey as String?,
      variantId: variant as String?,
    );
  }
}

class WorkoutRecord {
  static const unknownBodyPart = 'desconhecido';

  final String id;
  final String dateISO;
  final String routineName;
  final List<int> setsCompleted;
  final int totalReps;
  final int durationSec;
  final String bodyPart;
  final WorkoutAttribution? attribution;

  const WorkoutRecord({
    required this.id,
    required this.dateISO,
    required this.routineName,
    required this.setsCompleted,
    required this.totalReps,
    required this.durationSec,
    required this.bodyPart,
    this.attribution,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateISO': dateISO,
        'routineName': routineName,
        'setsCompleted': setsCompleted,
        'totalReps': totalReps,
        'durationSec': durationSec,
        'bodyPart': bodyPart,
        if (attribution != null) 'attribution': attribution!.toJson(),
      };

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) {
    final date = json['dateISO'] as String;
    final bodyPart = json['bodyPart'] as String? ?? 'queixo';
    final attribution = decodeAttribution(json['attribution'], date, bodyPart);
    return WorkoutRecord(
      id: json['id'] as String,
      dateISO: date,
      routineName: json['routineName'] as String,
      setsCompleted: (json['setsCompleted'] as List<dynamic>)
          .map((e) => (e as num).toInt())
          .toList(),
      totalReps: (json['totalReps'] as num).toInt(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      bodyPart: bodyPart,
      attribution: attribution,
    );
  }

  static WorkoutAttribution? decodeAttribution(
      Object? raw, String date, String bodyPart) {
    if (raw == null) return null;
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Metadados da sessão inválidos');
    }
    final attribution = WorkoutAttribution.fromJson(raw, expectedDay: date);
    if (attribution.bodyPart.name != bodyPart) {
      throw const FormatException('Metadados da sessão inconsistentes');
    }
    return attribution;
  }
}

class TrainingPlan {
  final String id;
  final String phase;
  final String level;
  final String title;
  final String description;
  final String focus;
  final int weeks;
  final List<int> weeklyTargets;
  final int hydrationMl;
  final String nutritionTip;
  final PushUpRoutine starterRoutine;

  const TrainingPlan({
    required this.id,
    required this.phase,
    required this.level,
    required this.title,
    required this.description,
    required this.focus,
    required this.weeks,
    required this.weeklyTargets,
    required this.hydrationMl,
    required this.nutritionTip,
    required this.starterRoutine,
  });

  int get totalTarget => weeklyTargets.fold(0, (sum, value) => sum + value);
}

class PushUpChallenge {
  static const variantExplorerId = 'variant_explorer';
  static const sevenDayStreakId = 'seven_day_streak';
  static const hundredWeekId = 'hundred_week';
  static const hundredWeekGoal = 100;
  static const pyramidPeakId = 'pyramid_peak';
  static const pyramidSets = [10, 15, 20, 15, 10];
  static const tempoControlId = 'tempo_control';
  static const tempoGoal = 5;
  static const tempoDescentSeconds = 3;
  static const tempoRoutine = PushUpRoutine(
    id: 'challenge_tempo_v1',
    name: 'Tempo sob tensão · sessão',
    sets: [5, 5, 5],
    restSeconds: 60,
    description:
        'Desce em $tempoDescentSeconds s e sobe com controlo. O ritmo não é medido.',
  );

  /// This counts recorded sessions of the preset, not measured movement.
  static int recordedTempoSessions(Iterable<WorkoutRecord> history,
      {required DateTime today}) {
    final cutoff = DateTime.utc(today.year, today.month, today.day);
    final ids = <String>{};
    bool matches(List<int> sets) =>
        sets.length == tempoRoutine.sets.length &&
        sets.indexed.every((entry) => entry.$2 == tempoRoutine.sets[entry.$1]);
    final expectedTotal = tempoRoutine.sets.fold(0, (sum, reps) => sum + reps);
    for (final workout in history) {
      final attribution = workout.attribution;
      if (attribution == null ||
          attribution.routineId != tempoRoutine.id ||
          !matches(attribution.targetSets) ||
          !matches(workout.setsCompleted) ||
          workout.totalReps != expectedTotal ||
          workout.id.isEmpty) {
        continue;
      }
      final day = WorkoutAttribution.parseDay(workout.dateISO);
      if (day == null || day.isAfter(cutoff)) continue;
      ids.add(workout.id);
      if (ids.length >= tempoGoal) break;
    }
    return ids.length;
  }

  static int countPracticedVariants(Iterable<WorkoutRecord> history) {
    final variants = <PushUpVariant>{};
    for (final workout in history) {
      if (workout.totalReps <= 0) continue;
      final variant = PushUpVariant.fromId(workout.attribution?.variantId);
      if (variant != null) variants.add(variant);
      if (variants.length == PushUpVariant.values.length) break;
    }
    return variants.length;
  }

  static int longestRecordedStreak(Iterable<WorkoutRecord> history,
      {required DateTime today}) {
    // Use civil dates, not hours elapsed between local midnights.
    int ordinal(DateTime date) =>
        date.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final lastAllowed =
        ordinal(DateTime.utc(today.year, today.month, today.day));
    final days = <int>{};
    for (final workout in history) {
      if (workout.totalReps <= 0) continue;
      final date = WorkoutAttribution.parseDay(workout.dateISO);
      if (date == null) continue;
      final day = ordinal(date);
      if (day <= lastAllowed) days.add(day);
    }
    var longest = 0;
    for (final start in days) {
      if (days.contains(start - 1)) continue;
      var next = start + 1;
      while (days.contains(next)) {
        next++;
      }
      if (next - start > longest) longest = next - start;
    }
    return longest;
  }

  /// The best total from one Monday–Sunday civil week. This measures
  /// recorded volume, not technique, and uses the workout's original day.
  static int bestRecordedWeek(
    Iterable<WorkoutRecord> history, {
    required DateTime today,
  }) {
    final cutoff = DateTime.utc(today.year, today.month, today.day);
    final byMonday = <DateTime, int>{};
    var best = 0;
    for (final workout in history) {
      if (workout.totalReps <= 0) continue;
      final day = WorkoutAttribution.parseDay(workout.dateISO);
      if (day == null || day.isAfter(cutoff)) continue;
      final monday = day.subtract(
        Duration(days: day.weekday - DateTime.monday),
      );
      final total = (byMonday[monday] ?? 0) + workout.totalReps;
      byMonday[monday] = total;
      if (total > best) best = total;
    }
    return best;
  }

  /// Best matching start of one saved session. Never stitch sets together
  /// from different sessions or accept contradictory legacy totals.
  static int bestRecordedPyramid(Iterable<WorkoutRecord> history,
      {required DateTime today}) {
    final cutoff = DateTime.utc(today.year, today.month, today.day);
    var best = 0;
    for (final workout in history) {
      final sets = workout.setsCompleted;
      if (sets.length <= best || sets.length > pyramidSets.length) continue;
      final day = WorkoutAttribution.parseDay(workout.dateISO);
      if (day == null || day.isAfter(cutoff)) continue;
      if (sets.any((reps) => reps <= 0) ||
          sets.fold(0, (total, reps) => total + reps) != workout.totalReps) {
        continue;
      }
      var matched = 0;
      while (matched < sets.length && sets[matched] == pyramidSets[matched]) {
        matched++;
      }
      if (matched == pyramidSets.length) return matched;
      if (matched > best) best = matched;
    }
    return best;
  }

  ({int achieved, int goal})? progress(
    Iterable<WorkoutRecord> history, {
    required DateTime today,
  }) =>
      switch (id) {
        variantExplorerId => (
            achieved: countPracticedVariants(history),
            goal: PushUpVariant.values.length,
          ),
        sevenDayStreakId => (
            achieved: longestRecordedStreak(history, today: today),
            goal: days,
          ),
        hundredWeekId => (
            achieved: bestRecordedWeek(history, today: today),
            goal: hundredWeekGoal,
          ),
        pyramidPeakId => (
            achieved: bestRecordedPyramid(history, today: today),
            goal: pyramidSets.length,
          ),
        tempoControlId => (
            achieved: recordedTempoSessions(history, today: today),
            goal: tempoGoal,
          ),
        _ => null,
      };

  final String id;
  final String title;
  final String subtitle;
  final String target;
  final int days;
  final String hydrationTip;
  final String nutritionTip;

  const PushUpChallenge({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.target,
    required this.days,
    required this.hydrationTip,
    required this.nutritionTip,
  });
}

class GamificationState {
  int xp;
  int streak;
  String? lastActivityDate;
  final Set<String> completedPlanIds;
  final Set<String> completedChallengeIds;

  GamificationState(
      {this.xp = 0,
      this.streak = 0,
      this.lastActivityDate,
      Set<String>? completedPlanIds,
      Set<String>? completedChallengeIds})
      : completedPlanIds = completedPlanIds ?? <String>{},
        completedChallengeIds = completedChallengeIds ?? <String>{};

  int get level => (xp ~/ 250) + 1;
  int get currentLevelXp => xp % 250;
  double get levelProgress => currentLevelXp / 250;
  int get completedCount =>
      completedPlanIds.length + completedChallengeIds.length;

  void completePlan(String id) {
    if (completedPlanIds.add(id)) xp += 250;
  }

  void completeChallenge(String id) {
    if (completedChallengeIds.add(id)) xp += 100;
  }

  void registerWorkout(DateTime date) =>
      registerWorkoutDay(WorkoutAttribution.dayOf(date));

  /// XP is a retained achievement, independent of deleting history rows.
  /// An older or repeated day must not rewind the streak or award XP again.
  void registerWorkoutDay(String day) {
    final date = WorkoutAttribution.parseDay(day);
    if (date == null) return;
    final previous = lastActivityDate == null
        ? null
        : WorkoutAttribution.parseDay(lastActivityDate!);
    if (previous != null && !date.isAfter(previous)) return;
    streak = previous != null && date.difference(previous).inDays == 1
        ? streak + 1
        : 1;
    lastActivityDate = day;
    xp += 10;
  }

  Map<String, dynamic> toJson() => {
        'xp': xp,
        'streak': streak,
        'lastActivityDate': lastActivityDate,
        'completedPlanIds': completedPlanIds.toList(),
        'completedChallengeIds': completedChallengeIds.toList()
      };

  factory GamificationState.fromJson(Map<String, dynamic> json) =>
      GamificationState(
        xp: (json['xp'] as num?)?.toInt() ?? 0,
        streak: (json['streak'] as num?)?.toInt() ?? 0,
        lastActivityDate: json['lastActivityDate'] as String?,
        completedPlanIds: ((json['completedPlanIds'] as List<dynamic>?) ?? [])
            .whereType<String>()
            .toSet(),
        completedChallengeIds:
            ((json['completedChallengeIds'] as List<dynamic>?) ?? [])
                .whereType<String>()
                .toSet(),
      );
}

const List<TrainingPlan> kTrainingPlans = [
  TrainingPlan(
      id: 'foundation',
      phase: 'Fase 1',
      level: 'Iniciante',
      title: 'Fundação Técnica',
      description:
          'Constrói consistência com repetições limpas e pausas generosas.',
      focus: 'Técnica e hábito',
      weeks: 4,
      weeklyTargets: [30, 40, 50, 60],
      hydrationMl: 2000,
      nutritionTip:
          'Inclui proteína em 2–3 refeições e um hidrato simples antes do treino.',
      starterRoutine: PushUpRoutine(
          id: 'plan_foundation',
          name: 'Fundação Técnica',
          sets: [5, 5, 5],
          restSeconds: 90,
          description: '3×5 com amplitude confortável')),
  TrainingPlan(
      id: 'volume',
      phase: 'Fase 2',
      level: 'Base',
      title: 'Volume Progressivo',
      description:
          'Aumenta o volume semanal sem sacrificar o controlo do movimento.',
      focus: 'Volume e resistência',
      weeks: 6,
      weeklyTargets: [60, 75, 90, 105, 120, 135],
      hydrationMl: 2200,
      nutritionTip:
          'Após treinar, combina proteína, hidratos e vegetais dentro das próximas refeições.',
      starterRoutine: PushUpRoutine(
          id: 'plan_volume',
          name: 'Volume Progressivo',
          sets: [8, 8, 8, 8],
          restSeconds: 75,
          description: '4×8 com ritmo constante')),
  TrainingPlan(
      id: 'strength',
      phase: 'Fase 3',
      level: 'Intermédio',
      title: 'Força e Densidade',
      description:
          'Menos pausa, mais qualidade: aprende a produzir força sob fadiga moderada.',
      focus: 'Força relativa',
      weeks: 6,
      weeklyTargets: [90, 105, 120, 135, 150, 165],
      hydrationMl: 2400,
      nutritionTip:
          'Prioriza refeições completas; não uses jejum para compensar excesso de treino.',
      starterRoutine: PushUpRoutine(
          id: 'plan_strength',
          name: 'Força e Densidade',
          sets: [12, 10, 8, 8],
          restSeconds: 90,
          description: 'Séries descendentes com técnica')),
  TrainingPlan(
      id: 'advanced',
      phase: 'Fase 4',
      level: 'Avançado',
      title: 'Atleta de Peso Corporal',
      description:
          'Mistura variantes, tempo sob tensão e dias de recuperação inteligente.',
      focus: 'Potência e variantes',
      weeks: 8,
      weeklyTargets: [140, 160, 180, 200, 220, 240, 260, 280],
      hydrationMl: 2600,
      nutritionTip:
          'Distribui proteína ao longo do dia e acrescenta sal/eletrólitos apenas quando fizer sentido.',
      starterRoutine: PushUpRoutine(
          id: 'plan_advanced',
          name: 'Atleta de Peso Corporal',
          sets: [15, 15, 12, 12, 10],
          restSeconds: 75,
          description: 'Volume alto com variantes controladas')),
  TrainingPlan(
      id: 'pro',
      phase: 'Fase 5',
      level: 'Pro',
      title: 'Performance Pro',
      description:
          'Ciclo de performance para quem já domina volume e procura desafios técnicos.',
      focus: 'Performance e domínio',
      weeks: 8,
      weeklyTargets: [220, 250, 280, 310, 340, 370, 400, 430],
      hydrationMl: 2800,
      nutritionTip:
          'Planeia energia e recuperação; sono e alimentação são parte do treino, não extras.',
      starterRoutine: PushUpRoutine(
          id: 'plan_pro',
          name: 'Performance Pro',
          sets: [20, 18, 16, 14, 12],
          restSeconds: 90,
          description: 'Pirâmide avançada com margem técnica')),
];

const List<PushUpChallenge> kPushUpChallenges = [
  PushUpChallenge(
      id: PushUpChallenge.sevenDayStreakId,
      title: 'Sequência de 7 dias',
      subtitle: 'Guarda um treino por dia durante sete dias consecutivos.',
      target: '7 dias consecutivos com treino',
      days: 7,
      hydrationTip:
          'Começa o dia com água e mantém pequenos copos ao longo do dia.',
      nutritionTip:
          'Não treines em défice agressivo; uma rotina sustentável vence a pressa.'),
  PushUpChallenge(
      id: PushUpChallenge.hundredWeekId,
      title: '100 flexões numa semana',
      subtitle: 'Soma os treinos guardados de segunda a domingo.',
      target: '100 repetições na mesma semana',
      days: 7,
      hydrationTip:
          'Usa a meta diária da aba Guia como referência, ajustada ao teu contexto.',
      nutritionTip:
          'Inclui proteína e hidratos nas refeições próximas do treino.'),
  PushUpChallenge(
      id: PushUpChallenge.tempoControlId,
      title: 'Tempo sob tensão',
      subtitle:
          'Segue a descida sugerida de ${PushUpChallenge.tempoDescentSeconds} segundos. A app conta sessões, não mede o ritmo.',
      target: '5 sessões completas de 3 × 5',
      days: 10,
      hydrationTip:
          'Sessões lentas também geram calor: hidrata-te antes e depois.',
      nutritionTip:
          'Uma refeição simples pré-treino ajuda a manter a qualidade.'),
  PushUpChallenge(
      id: PushUpChallenge.variantExplorerId,
      title: 'Explorador de variantes',
      subtitle: 'Guarda pelo menos um treino em cada um dos quatro apoios.',
      target: '4 variantes praticadas',
      days: 14,
      hydrationTip:
          'Mantém água disponível durante o treino, sem forçar excesso.',
      nutritionTip:
          'Começa pelas variantes mais fáceis e progride apenas quando a técnica for estável.'),
  PushUpChallenge(
      id: PushUpChallenge.pyramidPeakId,
      title: 'Pico da pirâmide',
      subtitle: 'Completa as cinco séries exatas, por ordem, num único treino.',
      target: '10–15–20–15–10',
      days: 14,
      hydrationTip:
          'Em dias de maior volume, aumenta líquidos conforme suor e clima.',
      nutritionTip:
          'Recupera com uma refeição completa e prioriza uma boa noite de sono.'),
];

const List<NatalDayPlan> kNatalPlan = [
  NatalDayPlan(
      day: '2026-12-03',
      label: '03/12 (Qui)',
      total: 50,
      sets: [10, 10, 10, 10, 10],
      note: 'Início do desafio'),
  NatalDayPlan(
      day: '2026-12-04',
      label: '04/12 (Sex)',
      total: 55,
      sets: [15, 10, 10, 10, 10],
      note: 'Subida gradual'),
  NatalDayPlan(
      day: '2026-12-05',
      label: '05/12 (Sáb)',
      total: 60,
      sets: [15, 15, 15, 15]),
  NatalDayPlan(
      day: '2026-12-06',
      label: '06/12 (Dom)',
      total: 40,
      sets: [10, 10, 10, 10],
      note: 'Recuperação leve'),
  NatalDayPlan(
      day: '2026-12-07',
      label: '07/12 (Seg)',
      total: 65,
      sets: [15, 15, 15, 10, 10]),
  NatalDayPlan(
      day: '2026-12-08',
      label: '08/12 (Ter)',
      total: 70,
      sets: [20, 15, 15, 10, 10]),
  NatalDayPlan(
      day: '2026-12-09',
      label: '09/12 (Qua)',
      total: 75,
      sets: [15, 15, 15, 15, 15]),
  NatalDayPlan(
      day: '2026-12-10',
      label: '10/12 (Qui)',
      total: 80,
      sets: [20, 20, 20, 20]),
  NatalDayPlan(
      day: '2026-12-11',
      label: '11/12 (Sex)',
      total: 85,
      sets: [20, 20, 15, 15, 15]),
  NatalDayPlan(
      day: '2026-12-12',
      label: '12/12 (Sáb)',
      total: 90,
      sets: [25, 20, 15, 15, 15]),
  NatalDayPlan(
      day: '2026-12-13',
      label: '13/12 (Dom)',
      total: 50,
      sets: [10, 10, 10, 10, 10],
      note: 'Recuperação leve'),
  NatalDayPlan(
      day: '2026-12-14',
      label: '14/12 (Seg)',
      total: 95,
      sets: [25, 20, 20, 15, 15]),
  NatalDayPlan(
      day: '2026-12-15',
      label: '15/12 (Ter)',
      total: 100,
      sets: [25, 25, 25, 25],
      note: 'Marca dos 100/sessão'),
  NatalDayPlan(
      day: '2026-12-16',
      label: '16/12 (Qua)',
      total: 100,
      sets: [20, 20, 20, 20, 20],
      note: 'Consolidação'),
  NatalDayPlan(
      day: '2026-12-17',
      label: '17/12 (Qui)',
      total: 105,
      sets: [25, 20, 20, 20, 20]),
  NatalDayPlan(
      day: '2026-12-18',
      label: '18/12 (Sex)',
      total: 110,
      sets: [25, 25, 20, 20, 20]),
  NatalDayPlan(
      day: '2026-12-19',
      label: '19/12 (Sáb)',
      total: 115,
      sets: [30, 25, 20, 20, 20]),
  NatalDayPlan(
      day: '2026-12-20',
      label: '20/12 (Dom)',
      total: 60,
      sets: [15, 15, 15, 15],
      note: 'Recuperação leve'),
  NatalDayPlan(
      day: '2026-12-21',
      label: '21/12 (Seg)',
      total: 120,
      sets: [30, 30, 30, 30]),
  NatalDayPlan(
      day: '2026-12-22',
      label: '22/12 (Ter)',
      total: 125,
      sets: [30, 25, 25, 25, 20]),
  NatalDayPlan(
      day: '2026-12-23',
      label: '23/12 (Qua)',
      total: 135,
      sets: [35, 30, 25, 25, 20]),
  NatalDayPlan(
      day: '2026-12-24',
      label: '24/12 (Qui)',
      total: 100,
      sets: [20, 20, 20, 20, 20],
      note: 'Pré-Natal leve'),
  NatalDayPlan(
      day: '2026-12-25',
      label: '25/12 (Sex)',
      total: 150,
      sets: [30, 30, 30, 30, 30],
      note: 'Meta de Natal'),
];

const List<PushUpRoutine> kDefaultRoutines = [
  PushUpRoutine(
    id: 'natal_03_12',
    name: 'Desafio Natal — Dia 03/12 (50)',
    sets: [10, 10, 10, 10, 10],
    restSeconds: 60,
    description: 'Sessão inicial do desafio de Natal (5×10)',
  ),
  PushUpRoutine(
    id: 'free',
    name: 'Treino Livre (Sem Limite)',
    sets: [],
    restSeconds: 0,
    description: 'Conte livremente quantas flexões quiser sem meta fixa',
  ),
  PushUpRoutine(
    id: 'beginner',
    name: 'Base Iniciante (24)',
    sets: [8, 8, 8],
    restSeconds: 75,
    description: '3 séries de 8 repetições com pausa confortável',
  ),
  PushUpRoutine(
    id: 'pyramid',
    name: 'Pirâmide de Resistência (70)',
    sets: PushUpChallenge.pyramidSets,
    restSeconds: 60,
    description: 'Subida e descida progressiva de repetições',
  ),
  PushUpRoutine(
    id: 'hypertrophy',
    name: 'Hipertrofia Controlada (60)',
    sets: [15, 15, 15, 15],
    restSeconds: 90,
    description: '4×15 com descanso de 90s para foco técnico',
  ),
];
