import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../models/workout_models.dart';

class RoutinesScreen extends StatelessWidget {
  final List<PushUpRoutine> routines;
  final List<TrainingPlan> plans;
  final List<PushUpChallenge> challenges;
  final GamificationState gamification;
  final ValueChanged<PushUpRoutine> onStartRoutine;
  final ValueChanged<PushUpRoutine> onAddRoutine;
  final ValueChanged<String> onDeleteRoutine;
  final ValueChanged<String> onCompletePlan;
  final ValueChanged<String> onCompleteChallenge;

  const RoutinesScreen(
      {super.key,
      required this.routines,
      required this.plans,
      required this.challenges,
      required this.gamification,
      required this.onStartRoutine,
      required this.onAddRoutine,
      required this.onDeleteRoutine,
      required this.onCompletePlan,
      required this.onCompleteChallenge});

  void _openCreateDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final setsCtrl = TextEditingController(text: '15, 15, 12, 10');
    final restCtrl = TextEditingController(text: '60');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Nova Rotina'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Nome da rotina')),
          const SizedBox(height: 10),
          TextField(
              controller: setsCtrl,
              decoration:
                  const InputDecoration(labelText: 'Séries (ex: 15, 15, 10)')),
          const SizedBox(height: 10),
          TextField(
              controller: restCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Pausa (segundos)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final sets = setsCtrl.text
                  .split(',')
                  .map((s) => int.tryParse(s.trim()) ?? 0)
                  .where((n) => n > 0)
                  .toList();
              final rest = int.tryParse(restCtrl.text.trim()) ?? 60;
              if (name.isEmpty || sets.isEmpty) return;
              onAddRoutine(PushUpRoutine(
                  id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  sets: sets,
                  restSeconds: rest,
                  description: 'Rotina personalizada (${sets.length} séries)',
                  isCustom: true));
              Navigator.pop(ctx);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openCreateDialog(context),
          icon: const Icon(Icons.add),
          label: const Text('Nova Rotina')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          const Text('Caminho de evolução',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text(
              'Escolhe o nível certo para hoje. A progressão vem da consistência.',
              style: TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 14),
          _AchievementCard(state: gamification),
          const SizedBox(height: 14),
          ...plans.map((plan) => _PlanCard(
              plan: plan,
              completed: gamification.completedPlanIds.contains(plan.id),
              onStart: () => onStartRoutine(plan.starterRoutine),
              onComplete: () => onCompletePlan(plan.id))),
          const SizedBox(height: 8),
          const Text('Desafios da comunidade',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...challenges.map((challenge) => _ChallengeCard(
              challenge: challenge,
              completed:
                  gamification.completedChallengeIds.contains(challenge.id),
              onComplete: () => onCompleteChallenge(challenge.id))),
          const SizedBox(height: 8),
          const Text('As minhas rotinas',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...routines.map((r) => _RoutineCard(
              routine: r,
              onStart: () => onStartRoutine(r),
              onDelete: () => onDeleteRoutine(r.id))),
        ],
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  final GamificationState state;
  const _AchievementCard({required this.state});
  @override
  Widget build(BuildContext context) {
    return LiquidGlassCard(
      tint: AppColors.mint.withOpacity(0.10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.emoji_events, color: AppColors.amber, size: 25),
          const SizedBox(width: 9),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Nível ${state.level}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800)),
                Text('${state.xp} XP · ${state.completedCount} conquistas',
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 12)),
              ])),
          if (state.streak > 0)
            _Tag(
                icon: Icons.local_fire_department,
                text: '${state.streak} dias'),
        ]),
        const SizedBox(height: 11),
        ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
                value: state.levelProgress,
                minHeight: 9,
                backgroundColor: Colors.white10,
                valueColor: const AlwaysStoppedAnimation(AppColors.mint))),
        const SizedBox(height: 7),
        Text('${state.currentLevelXp}/250 XP para o próximo nível',
            style: const TextStyle(color: AppColors.muted, fontSize: 11)),
      ]),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final TrainingPlan plan;
  final bool completed;
  final VoidCallback onStart;
  final VoidCallback onComplete;
  const _PlanCard(
      {required this.plan,
      required this.completed,
      required this.onStart,
      required this.onComplete});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LiquidGlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                    color: AppColors.mint.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(9)),
                child: Text(plan.phase,
                    style: const TextStyle(
                        color: AppColors.mint,
                        fontWeight: FontWeight.w800,
                        fontSize: 11))),
            const SizedBox(width: 8),
            Text(plan.level,
                style: const TextStyle(
                    color: AppColors.amber,
                    fontWeight: FontWeight.w700,
                    fontSize: 12)),
            const Spacer(),
            if (completed)
              const Icon(Icons.verified, color: AppColors.mint, size: 20),
            const SizedBox(width: 6),
            Text('${plan.weeks} semanas',
                style: const TextStyle(color: AppColors.muted, fontSize: 11)),
          ]),
          const SizedBox(height: 9),
          Text(plan.title,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          Text(plan.description,
              style: const TextStyle(
                  color: AppColors.muted, fontSize: 12, height: 1.3)),
          const SizedBox(height: 9),
          Wrap(spacing: 7, runSpacing: 6, children: [
            _Tag(icon: Icons.bolt, text: plan.focus),
            _Tag(icon: Icons.water_drop, text: '${plan.hydrationMl} ml/dia'),
            _Tag(
                icon: Icons.trending_up,
                text: '${plan.totalTarget} reps no ciclo')
          ]),
          const SizedBox(height: 10),
          Text('Nutrição: ${plan.nutritionTip}',
              style: const TextStyle(
                  color: AppColors.muted, fontSize: 11, height: 1.3)),
          const SizedBox(height: 9),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            FilledButton.tonal(
                onPressed: onStart, child: const Text('Treinar base')),
            const SizedBox(width: 8),
            OutlinedButton(
                onPressed: completed ? null : onComplete,
                child: Text(completed ? 'Concluído' : 'Marcar fase')),
          ]),
        ]),
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  final PushUpChallenge challenge;
  final bool completed;
  final VoidCallback onComplete;
  const _ChallengeCard(
      {required this.challenge,
      required this.completed,
      required this.onComplete});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidGlassCard(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(completed ? Icons.verified : Icons.flag_outlined,
                color: completed ? AppColors.mint : AppColors.amber, size: 19),
            const SizedBox(width: 8),
            Expanded(
                child: Text(challenge.title,
                    style: const TextStyle(fontWeight: FontWeight.w800))),
            Text('${challenge.days} dias',
                style: const TextStyle(color: AppColors.muted, fontSize: 11))
          ]),
          const SizedBox(height: 5),
          Text(challenge.subtitle,
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 7),
          Text('Meta: ${challenge.target}',
              style: const TextStyle(
                  color: AppColors.mint,
                  fontWeight: FontWeight.w700,
                  fontSize: 12)),
          const SizedBox(height: 6),
          Text('Hidratação: ${challenge.hydrationTip}',
              style: const TextStyle(color: AppColors.muted, fontSize: 11)),
          Text('Nutrição: ${challenge.nutritionTip}',
              style: const TextStyle(color: AppColors.muted, fontSize: 11)),
          const SizedBox(height: 8),
          Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                  onPressed: completed ? null : onComplete,
                  child: Text(completed ? 'Concluído' : 'Concluir desafio'))),
        ]),
      ),
    );
  }
}

class _RoutineCard extends StatelessWidget {
  final PushUpRoutine routine;
  final VoidCallback onStart;
  final VoidCallback onDelete;
  const _RoutineCard(
      {required this.routine, required this.onStart, required this.onDelete});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        color: const Color(0xFF0F172A),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF1E293B))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(routine.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15))),
              if (routine.isCustom)
                IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: Color(0xFFF87171), size: 20),
                    onPressed: onDelete)
            ]),
            Text(routine.description,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(
                  routine.sets.isEmpty
                      ? 'Modo livre'
                      : '${routine.sets.join(' + ')} (${routine.totalReps}) · ${routine.restSeconds}s pausa',
                  style: const TextStyle(
                      color: Color(0xFFFBBF24),
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              FilledButton.tonal(
                  onPressed: onStart, child: const Text('Treinar'))
            ]),
          ]),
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
          color: Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: AppColors.mint),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 10, color: AppColors.muted))
      ]));
}
