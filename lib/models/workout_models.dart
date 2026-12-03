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
  beep('Beep'),
  voice('Voz (PT)'),
  mute('Silencioso');

  const SoundMode(this.label);
  final String label;
}

class AppSettings {
  BodyPartTarget bodyPart;
  int restSeconds;
  int cooldownMs;
  SoundMode soundMode;
  bool vibrate;
  bool keepScreenOn;
  bool doubleSessionNatal;

  AppSettings({
    this.bodyPart = BodyPartTarget.queixo,
    this.restSeconds = 60,
    this.cooldownMs = 600,
    this.soundMode = SoundMode.beep,
    this.vibrate = true,
    this.keepScreenOn = true,
    this.doubleSessionNatal = true,
  });

  Map<String, dynamic> toJson() => {
        'bodyPart': bodyPart.name,
        'restSeconds': restSeconds,
        'cooldownMs': cooldownMs,
        'soundMode': soundMode.name,
        'vibrate': vibrate,
        'keepScreenOn': keepScreenOn,
        'doubleSessionNatal': doubleSessionNatal,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      bodyPart: BodyPartTarget.values.firstWhere(
        (e) => e.name == json['bodyPart'],
        orElse: () => BodyPartTarget.queixo,
      ),
      restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 60,
      cooldownMs: (json['cooldownMs'] as num?)?.toInt() ?? 600,
      soundMode: SoundMode.values.firstWhere(
        (e) => e.name == json['soundMode'],
        orElse: () => SoundMode.beep,
      ),
      vibrate: json['vibrate'] as bool? ?? true,
      keepScreenOn: json['keepScreenOn'] as bool? ?? true,
      doubleSessionNatal: json['doubleSessionNatal'] as bool? ?? true,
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
      sets: (json['sets'] as List<dynamic>).map((e) => (e as num).toInt()).toList(),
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
      setsCompleted: (json['setsCompleted'] as List<dynamic>).map((e) => (e as num).toInt()).toList(),
      totalReps: (json['totalReps'] as num).toInt(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      bodyPart: json['bodyPart'] as String? ?? 'queixo',
    );
  }
}

const List<NatalDayPlan> kNatalPlan = [
  NatalDayPlan(day: '2026-12-03', label: '03/12 (Qui)', total: 50, sets: [10, 10, 10, 10, 10], note: 'Início do desafio'),
  NatalDayPlan(day: '2026-12-04', label: '04/12 (Sex)', total: 55, sets: [15, 10, 10, 10, 10], note: 'Subida gradual'),
  NatalDayPlan(day: '2026-12-05', label: '05/12 (Sáb)', total: 60, sets: [15, 15, 15, 15]),
  NatalDayPlan(day: '2026-12-06', label: '06/12 (Dom)', total: 40, sets: [10, 10, 10, 10], note: 'Recuperação leve'),
  NatalDayPlan(day: '2026-12-07', label: '07/12 (Seg)', total: 65, sets: [15, 15, 15, 10, 10]),
  NatalDayPlan(day: '2026-12-08', label: '08/12 (Ter)', total: 70, sets: [20, 15, 15, 10, 10]),
  NatalDayPlan(day: '2026-12-09', label: '09/12 (Qua)', total: 75, sets: [15, 15, 15, 15, 15]),
  NatalDayPlan(day: '2026-12-10', label: '10/12 (Qui)', total: 80, sets: [20, 20, 20, 20]),
  NatalDayPlan(day: '2026-12-11', label: '11/12 (Sex)', total: 85, sets: [20, 20, 15, 15, 15]),
  NatalDayPlan(day: '2026-12-12', label: '12/12 (Sáb)', total: 90, sets: [25, 20, 15, 15, 15]),
  NatalDayPlan(day: '2026-12-13', label: '13/12 (Dom)', total: 50, sets: [10, 10, 10, 10, 10], note: 'Recuperação leve'),
  NatalDayPlan(day: '2026-12-14', label: '14/12 (Seg)', total: 95, sets: [25, 20, 20, 15, 15]),
  NatalDayPlan(day: '2026-12-15', label: '15/12 (Ter)', total: 100, sets: [25, 25, 25, 25], note: 'Marca dos 100/sessão'),
  NatalDayPlan(day: '2026-12-16', label: '16/12 (Qua)', total: 100, sets: [20, 20, 20, 20, 20], note: 'Consolidação'),
  NatalDayPlan(day: '2026-12-17', label: '17/12 (Qui)', total: 105, sets: [25, 20, 20, 20, 20]),
  NatalDayPlan(day: '2026-12-18', label: '18/12 (Sex)', total: 110, sets: [25, 25, 20, 20, 20]),
  NatalDayPlan(day: '2026-12-19', label: '19/12 (Sáb)', total: 115, sets: [30, 25, 20, 20, 20]),
  NatalDayPlan(day: '2026-12-20', label: '20/12 (Dom)', total: 60, sets: [15, 15, 15, 15], note: 'Recuperação leve'),
  NatalDayPlan(day: '2026-12-21', label: '21/12 (Seg)', total: 120, sets: [30, 30, 30, 30]),
  NatalDayPlan(day: '2026-12-22', label: '22/12 (Ter)', total: 125, sets: [30, 25, 25, 25, 20]),
  NatalDayPlan(day: '2026-12-23', label: '23/12 (Qua)', total: 135, sets: [35, 30, 25, 25, 20]),
  NatalDayPlan(day: '2026-12-24', label: '24/12 (Qui)', total: 100, sets: [20, 20, 20, 20, 20], note: 'Pré-Natal leve'),
  NatalDayPlan(day: '2026-12-25', label: '25/12 (Sex)', total: 150, sets: [30, 30, 30, 30, 30], note: 'Meta de Natal'),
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
    restSeconds: 60,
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
