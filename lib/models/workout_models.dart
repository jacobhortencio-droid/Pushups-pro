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
  mute('Silencioso');

  const SoundMode(this.label);
  final String label;
}

enum CountingMode {
  manual('Manual'),
  camera('Câmara');

  const CountingMode(this.label);
  final String label;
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

  const PushUpRoutine({
    required this.id,
    required this.name,
    required this.sets,
    required this.restSeconds,
    required this.description,
    this.isCustom = false,
    this.natalKey,
  });

  int get totalReps => sets.fold(0, (a, b) => a + b);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sets': sets,
        'restSeconds': restSeconds,
        'description': description,
        'isCustom': isCustom,
      };

  factory PushUpRoutine.fromJson(Map<String, dynamic> json) {
    return PushUpRoutine(
      id: json['id'] as String,
      name: json['name'] as String,
      sets: (json['sets'] as List<dynamic>)
          .map((e) => (e as num).toInt())
          .toList(),
      restSeconds: (json['restSeconds'] as num).toInt(),
      description: json['description'] as String? ?? '',
      isCustom: json['isCustom'] as bool? ?? true,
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

class WorkoutRecord {
  final String id;
  final String dateISO;
  final String routineName;
  final List<int> setsCompleted;
  final int totalReps;
  final int durationSec;
  final String bodyPart;

  const WorkoutRecord({
    required this.id,
    required this.dateISO,
    required this.routineName,
    required this.setsCompleted,
    required this.totalReps,
    required this.durationSec,
    required this.bodyPart,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateISO': dateISO,
        'routineName': routineName,
        'setsCompleted': setsCompleted,
        'totalReps': totalReps,
        'durationSec': durationSec,
        'bodyPart': bodyPart,
      };

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) {
    return WorkoutRecord(
      id: json['id'] as String,
      dateISO: json['dateISO'] as String,
      routineName: json['routineName'] as String,
      setsCompleted: (json['setsCompleted'] as List<dynamic>)
          .map((e) => (e as num).toInt())
          .toList(),
      totalReps: (json['totalReps'] as num).toInt(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      bodyPart: json['bodyPart'] as String? ?? 'queixo',
    );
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

  void registerWorkout(DateTime date) {
    final day = date.toIso8601String().substring(0, 10);
    if (lastActivityDate == day) return;
    final previous =
        lastActivityDate == null ? null : DateTime.tryParse(lastActivityDate!);
    final yesterday = DateTime(date.year, date.month, date.day - 1);
    streak = previous != null &&
            DateTime(previous.year, previous.month, previous.day) == yesterday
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
      id: 'seven_day_streak',
      title: 'Sequência de 7 dias',
      subtitle: 'Aparece todos os dias, mesmo que seja para uma sessão leve.',
      target: '7 sessões consistentes',
      days: 7,
      hydrationTip:
          'Começa o dia com água e mantém pequenos copos ao longo do dia.',
      nutritionTip:
          'Não treines em défice agressivo; uma rotina sustentável vence a pressa.'),
  PushUpChallenge(
      id: 'hundred_week',
      title: '100 com qualidade',
      subtitle: 'Acumula 100 repetições na semana, em séries confortáveis.',
      target: '100 repetições/semana',
      days: 7,
      hydrationTip:
          'Usa a meta diária da aba Guia como referência, ajustada ao teu contexto.',
      nutritionTip:
          'Inclui proteína e hidratos nas refeições próximas do treino.'),
  PushUpChallenge(
      id: 'tempo_control',
      title: 'Tempo sob tensão',
      subtitle:
          'Desce em 3 segundos e sobe com controlo durante cinco sessões.',
      target: '5 sessões técnicas',
      days: 10,
      hydrationTip:
          'Sessões lentas também geram calor: hidrata-te antes e depois.',
      nutritionTip:
          'Uma refeição simples pré-treino ajuda a manter a qualidade.'),
  PushUpChallenge(
      id: 'variant_explorer',
      title: 'Explorador de variantes',
      subtitle: 'Experimenta quatro variações mantendo amplitude e postura.',
      target: '4 variantes dominadas',
      days: 14,
      hydrationTip:
          'Mantém água disponível durante o treino, sem forçar excesso.',
      nutritionTip:
          'Começa pelas variantes mais fáceis e progride apenas quando a técnica for estável.'),
  PushUpChallenge(
      id: 'pyramid_peak',
      title: 'Pico da pirâmide',
      subtitle: 'Sobe e desce numa pirâmide sem falhar a forma.',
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
    sets: [10, 15, 20, 15, 10],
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
