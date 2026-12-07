import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../models/foundation_plan.dart';
import '../models/personal_season.dart';
import '../models/workout_models.dart';
import '../models/routine_limits.dart';
import 'foundation_plan_card.dart';

class RoutinesScreen extends StatelessWidget {
  final List<PushUpRoutine> routines;
  final List<TrainingPlan> plans;
  final List<PushUpChallenge> challenges;
  final GamificationState gamification;
  final List<WorkoutRecord> history;
  final FoundationEnrollment? foundation;
  final ValueChanged<PushUpRoutine> onStartRoutine;
  final ValueChanged<List<PushUpRoutine>> onChangeRoutines;
  final Future<void> Function(DateTime startDate, bool lighter)
      onEnrollFoundation;
  final ValueChanged<String> onCompleteChallenge;
  final DateTime Function()? clock;

  const RoutinesScreen({
    super.key,
    required this.routines,
    required this.plans,
    required this.challenges,
    required this.gamification,
    this.history = const [],
    this.foundation,
    required this.onStartRoutine,
    required this.onChangeRoutines,
    required this.onEnrollFoundation,
    required this.onCompleteChallenge,
    this.clock,
  });

  Future<void> _openEditor(
    BuildContext context, {
    PushUpRoutine? original,
    bool duplicate = false,
  }) async {
    final routine = await showDialog<PushUpRoutine>(
      context: context,
      builder: (_) => _RoutineEditor(original: original, duplicate: duplicate),
    );
    if (!context.mounted || routine == null) return;
    if (original == null || duplicate) {
      onChangeRoutines([...routines, routine]);
    } else {
      onChangeRoutines(
        routines.map((r) => r.id == original.id ? routine : r).toList(),
      );
    }
  }

  void _archive(PushUpRoutine routine, bool archived) {
    onChangeRoutines(
      routines.map((r) {
        if (r.id != routine.id) return r;
        return PushUpRoutine(
          id: r.id,
          name: r.name,
          sets: r.sets,
          restSeconds: r.restSeconds,
          setRestSeconds: r.setRestSeconds,
          description: r.description,
          isCustom: r.isCustom,
          natalKey: r.natalKey,
          archived: archived,
        );
      }).toList(),
    );
  }

  void _move(List<PushUpRoutine> available, int index, int offset) {
    final copy = [...routines];
    final source = copy.indexOf(available[index]);
    final target = copy.indexOf(available[index + offset]);
    final routine = copy[source];
    copy[source] = copy[target];
    copy[target] = routine;
    onChangeRoutines(copy);
  }

  @override
  Widget build(BuildContext context) {
    final available = routines.where((r) => !r.archived).toList();
    final today = clock?.call() ?? DateTime.now();
    final archived = routines.where((r) => r.archived).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Nova rotina'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          const Text(
            'Caminho de evolução',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Escolhe o nível certo para hoje. A progressão vem da consistência.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          _AchievementCard(state: gamification),
          const SizedBox(height: 14),
          if (plans.any((plan) => plan.id == FoundationEnrollment.planId))
            FoundationPlanCard(
              enrollment: foundation,
              onEnroll: onEnrollFoundation,
              onStart: onStartRoutine,
            ),
          const SizedBox(height: 12),
          const Text(
            'As minhas rotinas',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < available.length; i++)
            _RoutineCard(
              routine: available[i],
              onStart: () => onStartRoutine(available[i]),
              onEdit: available[i].isCustom
                  ? () => _openEditor(context, original: available[i])
                  : null,
              onDuplicate: available[i].sets.isNotEmpty
                  ? () => _openEditor(
                        context,
                        original: available[i],
                        duplicate: true,
                      )
                  : null,
              onArchive: available[i].id == 'free'
                  ? null
                  : () => _archive(available[i], true),
              onMoveUp: i > 0 ? () => _move(available, i, -1) : null,
              onMoveDown: i + 1 < available.length
                  ? () => _move(available, i, 1)
                  : null,
            ),
          if (archived.isNotEmpty)
            ExpansionTile(
              title: Text('Rotinas arquivadas (${archived.length})'),
              children: [
                for (final routine in archived)
                  ListTile(
                    title: Text(routine.name),
                    trailing: IconButton(
                      tooltip: 'Restaurar ${routine.name}',
                      onPressed: () => _archive(routine, false),
                      icon: const Icon(Icons.unarchive_outlined),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          ExpansionTile(
            title: const Text('Rotinas de progressão'),
            subtitle: const Text('Sessões avulsas, sem inscrição em plano'),
            children: [
              for (final plan in plans)
                if (plan.id != FoundationEnrollment.planId)
                  ListTile(
                    title: Text(plan.title),
                    subtitle: Text('${plan.level} · ${plan.focus}'),
                    trailing: IconButton(
                      tooltip: 'Treinar ${plan.title}',
                      icon: const Icon(Icons.play_arrow),
                      onPressed: () => onStartRoutine(plan.starterRoutine),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 8),
          if (challenges.isNotEmpty)
            ExpansionTile(
              title: const Text('Desafios pessoais'),
              children: [
                _PersonalSeasonCard(
                  season:
                      PersonalSeason.current(today: today, history: history),
                ),
                for (final challenge in challenges)
                  _ChallengeCard(
                    key: ValueKey(challenge.id),
                    challenge: challenge,
                    completed: gamification.completedChallengeIds.contains(
                      challenge.id,
                    ),
                    progress: challenge.progress(history, today: today),
                    onComplete: () => onCompleteChallenge(challenge.id),
                    onStart: challenge.id == PushUpChallenge.tempoControlId
                        ? () => onStartRoutine(PushUpChallenge.tempoRoutine)
                        : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PersonalSeasonCard extends StatelessWidget {
  const _PersonalSeasonCard({required this.season});
  final PersonalSeason season;

  @override
  Widget build(BuildContext context) {
    const months = [
      'janeiro',
      'fevereiro',
      'março',
      'abril',
      'maio',
      'junho',
      'julho',
      'agosto',
      'setembro',
      'outubro',
      'novembro',
      'dezembro',
    ];
    const goal = PersonalSeason.activeDaysGoal;
    final month = months[season.startsOn.month - 1];
    final count = season.daysWithWorkout;
    final progress = min(count, goal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LiquidGlassCard(
        tint: AppColors.violet.withAlpha(19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.calendar_month_outlined, color: AppColors.violet),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text('Temporada de $month',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            const SizedBox(height: 6),
            Text(season.goalReached
                ? 'Meta do mês atingida'
                : '$progress de $goal dias de treino'),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (var index = 0; index < goal; index++)
                    Expanded(
                      child: Container(
                        height: 5,
                        margin:
                            EdgeInsets.only(right: index + 1 == goal ? 0 : 4),
                        decoration: BoxDecoration(
                          color: index < progress
                              ? AppColors.mint
                              : AppColors.line,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text('Cada dia com flexões guardadas conta uma vez. '
                'A meta renova no primeiro dia do mês, sem alterar o histórico, o XP ou o Desafio de Natal.'),
          ],
        ),
      ),
    );
  }
}

class _RoutineEditor extends StatefulWidget {
  final PushUpRoutine? original;
  final bool duplicate;

  const _RoutineEditor({required this.original, required this.duplicate});

  @override
  State<_RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends State<_RoutineEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _sets, _rest, _setPauses;
  late bool _inheritRest;

  @override
  void initState() {
    super.initState();
    final original = widget.original;
    final name = original?.name ?? '';
    const prefix = 'Cópia de ';
    _name = TextEditingController(
      text: widget.duplicate &&
              name.length + prefix.length <= RoutineLimits.maxNameLength
          ? '$prefix$name'
          : name,
    );
    _sets = TextEditingController(text: original?.sets.join(', ') ?? '8, 8, 8');
    _rest = TextEditingController(
      text: original != null && original.restSeconds > 0
          ? '${original.restSeconds}'
          : '60',
    );
    _setPauses = TextEditingController(
      text: original?.setRestSeconds?.map((s) => s ?? '-').join(', ') ?? '',
    );
    _inheritRest = original?.restSeconds == 0;
  }

  @override
  void dispose() {
    _name.dispose();
    _sets.dispose();
    _rest.dispose();
    _setPauses.dispose();
    super.dispose();
  }

  List<int?>? _parsePauses(List<int> sets) {
    final text = _setPauses.text.trim();
    if (text.isEmpty) return const [];
    final parts = text.split(RegExp(r'[,;]'));
    if (parts.length != sets.length - 1) return null;
    final result = <int?>[];
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed == '-') {
        result.add(null);
      } else {
        final seconds = RoutineLimits.parseRest(trimmed);
        if (seconds == null) return null;
        result.add(seconds);
      }
    }
    return result;
  }

  void _save() {
    if (_form.currentState?.validate() != true) return;
    final sets = RoutineLimits.parseSets(_sets.text)!;
    final overrides = _parsePauses(sets)!;
    final editing = widget.original != null && !widget.duplicate;
    Navigator.pop(
      context,
      PushUpRoutine(
        id: editing ? widget.original!.id : _newId(),
        name: _name.text.trim(),
        sets: List.unmodifiable(sets),
        restSeconds: _inheritRest ? 0 : RoutineLimits.parseRest(_rest.text)!,
        setRestSeconds: overrides.any((seconds) => seconds != null)
            ? List.unmodifiable(overrides)
            : null,
        description: 'Rotina personalizada (${sets.length} séries)',
        isCustom: true,
      ),
    );
  }

  String _newId() {
    final random = Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'custom_$suffix';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        backgroundColor: AppColors.surface,
        title: Text(
          widget.duplicate
              ? 'Duplicar rotina'
              : widget.original == null
                  ? 'Nova rotina'
                  : 'Editar rotina',
        ),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                maxLength: RoutineLimits.maxNameLength,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Nome da rotina'),
                validator: (value) {
                  final name = (value ?? '').trim();
                  if (name.isEmpty) return 'Escreve um nome para a rotina.';
                  if (name.length > RoutineLimits.maxNameLength) {
                    return 'Usa um nome mais curto.';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: _sets,
                maxLength: RoutineLimits.maxSets * 9,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Séries (ex.: 8, 8, 8)',
                ),
                validator: (value) =>
                    RoutineLimits.parseSets(value ?? '') == null
                        ? 'Separa repetições inteiras positivas por vírgulas.'
                        : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Usar pausa das definições'),
                value: _inheritRest,
                onChanged: (value) => setState(() => _inheritRest = value),
              ),
              if (!_inheritRest)
                TextFormField(
                  controller: _rest,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Pausa base (segundos)',
                  ),
                  validator: (value) =>
                      RoutineLimits.parseRest(value ?? '') == null
                          ? 'Escolhe uma pausa entre 1 e 600 segundos.'
                          : null,
                ),
              TextFormField(
                controller: _setPauses,
                maxLength: RoutineLimits.maxSets * 5,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _save(),
                decoration: const InputDecoration(
                  labelText: 'Pausas entre séries (opcional)',
                  helperText:
                      'Uma por intervalo. Usa o hífen (-) para a pausa base.',
                  helperMaxLines: 3,
                  hintText: 'Ex.: 45, -, 90',
                ),
                validator: (_) {
                  final sets = RoutineLimits.parseSets(_sets.text);
                  if (sets == null || _parsePauses(sets) != null) return null;
                  return 'Indica ${sets.length - 1} pausas (1–600 s ou -).';
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _save, child: const Text('Guardar rotina')),
        ],
      );
}

class _AchievementCard extends StatelessWidget {
  final GamificationState state;
  const _AchievementCard({required this.state});
  @override
  Widget build(BuildContext context) {
    return LiquidGlassCard(
      tint: AppColors.mint.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events, color: AppColors.amber, size: 25),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nível ${state.level}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${state.xp} XP · ${state.completedCount} conquistas',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.streak > 0)
                _Tag(
                  icon: Icons.local_fire_department,
                  text: '${state.streak} dias',
                ),
            ],
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: state.levelProgress,
              minHeight: 9,
              backgroundColor: Colors.white10,
              valueColor: const AlwaysStoppedAnimation(AppColors.mint),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '${state.currentLevelXp}/250 XP para o próximo nível',
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  final PushUpChallenge challenge;
  final bool completed;
  final ({int achieved, int goal})? progress;
  final VoidCallback onComplete;
  final VoidCallback? onStart;
  const _ChallengeCard({
    super.key,
    required this.challenge,
    required this.completed,
    required this.progress,
    required this.onComplete,
    this.onStart,
  });
  @override
  Widget build(BuildContext context) {
    final status = progress;
    final canComplete =
        !completed && status != null && status.achieved >= status.goal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidGlassCard(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  completed ? Icons.verified : Icons.flag_outlined,
                  color: completed ? AppColors.mint : AppColors.amber,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    challenge.title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  status != null ? 'Sem prazo' : '${challenge.days} dias',
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              challenge.subtitle,
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 7),
            Text(
              'Meta: ${challenge.target}',
              style: const TextStyle(
                color: AppColors.mint,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            if (status != null && !completed) ...[
              const SizedBox(height: 6),
              Text(switch (challenge.id) {
                PushUpChallenge.variantExplorerId =>
                  '${status.achieved} de ${status.goal} variantes praticadas',
                PushUpChallenge.hundredWeekId =>
                  'Melhor semana: ${status.achieved} flexões · Meta: ${status.goal}',
                PushUpChallenge.pyramidPeakId =>
                  'Melhor treino: ${status.achieved} de ${status.goal} séries por ordem',
                PushUpChallenge.tempoControlId =>
                  '${status.achieved} de ${status.goal} sessões completas',
                _ =>
                  'Melhor sequência: ${status.achieved} de ${status.goal} dias',
              }),
              if (!canComplete &&
                  challenge.id == PushUpChallenge.variantExplorerId) ...[
                const SizedBox(height: 4),
                const Text('Várias sessões do mesmo apoio contam uma vez.'),
              ],
              if (!canComplete &&
                  challenge.id == PushUpChallenge.sevenDayStreakId) ...[
                const SizedBox(height: 4),
                const Text(
                  'Várias sessões no mesmo dia contam como um só dia.',
                ),
              ],
              if (!canComplete &&
                  challenge.id == PushUpChallenge.pyramidPeakId) ...[
                const SizedBox(height: 4),
                const Text(
                    'Usa a rotina Pirâmide de Resistência para seguir as cinco séries.'),
              ],
            ],
            const SizedBox(height: 6),
            Text(
              'Hidratação: ${challenge.hydrationTip}',
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
            Text(
              'Nutrição: ${challenge.nutritionTip}',
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  if (onStart != null)
                    FilledButton(
                      onPressed: onStart,
                      child: const Text('Treinar ritmo'),
                    ),
                  OutlinedButton(
                    onPressed: canComplete ? onComplete : null,
                    child: Text(completed ? 'Concluído' : 'Concluir desafio'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RoutineCommand { edit, duplicate, archive, moveUp, moveDown }

class _RoutineCard extends StatelessWidget {
  final PushUpRoutine routine;
  final VoidCallback onStart;
  final VoidCallback? onEdit, onDuplicate, onArchive, onMoveUp, onMoveDown;
  const _RoutineCard({
    required this.routine,
    required this.onStart,
    this.onEdit,
    this.onDuplicate,
    this.onArchive,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  Widget build(BuildContext context) {
    final callbacks = <_RoutineCommand, VoidCallback>{
      if (onEdit != null) _RoutineCommand.edit: onEdit!,
      if (onDuplicate != null) _RoutineCommand.duplicate: onDuplicate!,
      if (onMoveUp != null) _RoutineCommand.moveUp: onMoveUp!,
      if (onMoveDown != null) _RoutineCommand.moveDown: onMoveDown!,
      if (onArchive != null) _RoutineCommand.archive: onArchive!,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        color: AppColors.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      routine.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (callbacks.isNotEmpty)
                    PopupMenuButton<_RoutineCommand>(
                      tooltip: 'Opções de ${routine.name}',
                      onSelected: (command) => callbacks[command]?.call(),
                      itemBuilder: (_) => [
                        for (final command in callbacks.keys)
                          PopupMenuItem(
                            value: command,
                            child: Text(switch (command) {
                              _RoutineCommand.edit => 'Editar',
                              _RoutineCommand.duplicate => 'Duplicar',
                              _RoutineCommand.archive => 'Arquivar',
                              _RoutineCommand.moveUp => 'Mover para cima',
                              _RoutineCommand.moveDown => 'Mover para baixo',
                            }),
                          ),
                      ],
                    ),
                ],
              ),
              Text(
                routine.description,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                routine.sets.isEmpty
                    ? 'Modo livre'
                    : '${routine.sets.length} séries · ${routine.totalReps} repetições'
                        ' · ${routine.setRestSeconds != null ? 'Pausas por série' : routine.restSeconds == 0 ? 'Pausa das definições' : '${routine.restSeconds}s de pausa'}',
                style: const TextStyle(
                  color: AppColors.amber,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: onStart,
                  child: const Text('Treinar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Tag({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: AppColors.mint),
            const SizedBox(width: 4),
            Text(
              text,
              style: const TextStyle(fontSize: 10, color: AppColors.muted),
            ),
          ],
        ),
      );
}
