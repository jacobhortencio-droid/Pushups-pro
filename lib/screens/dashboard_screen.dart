import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../models/workout_models.dart';

class DashboardScreen extends StatelessWidget {
  final List<WorkoutRecord> history;
  final List<TrainingPlan> plans;
  final List<PushUpChallenge> challenges;
  final GamificationState gamification;
  final int hydrationMl;
  final VoidCallback onStartWorkout;
  final ValueChanged<TrainingPlan> onStartPlan;

  const DashboardScreen(
      {super.key,
      required this.history,
      required this.plans,
      required this.challenges,
      required this.gamification,
      required this.hydrationMl,
      required this.onStartWorkout,
      required this.onStartPlan});

  int get _weekReps => history
      .where((record) =>
          DateTime.tryParse(record.dateISO)
              ?.isAfter(DateTime.now().subtract(const Duration(days: 7))) ??
          false)
      .fold(0, (sum, record) => sum + record.totalReps);

  @override
  Widget build(BuildContext context) {
    final featuredPlan = plans.firstWhere(
        (plan) => !gamification.completedPlanIds.contains(plan.id),
        orElse: () => plans.last);
    final featuredChallenge = challenges.firstWhere(
        (challenge) =>
            !gamification.completedChallengeIds.contains(challenge.id),
        orElse: () => challenges.first);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      children: [
        _DashboardHeader(
            onStartWorkout: onStartWorkout, streak: gamification.streak),
        const SizedBox(height: 18),
        _MetricGrid(
            weekReps: _weekReps,
            streak: gamification.streak,
            level: gamification.level,
            hydrationMl: hydrationMl),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: LiquidGlassCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _CardLabel(
                        icon: Icons.insights, text: 'Atividade da semana'),
                    const SizedBox(height: 12),
                    Text('O teu ritmo está a construir consistência.',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('Volume acumulado · $_weekReps repetições',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12)),
                    const SizedBox(height: 14),
                    SizedBox(
                        height: 130,
                        child: CustomPaint(
                            painter: _ActivityChartPainter(),
                            child: const SizedBox.expand())),
                  ]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
              flex: 2,
              child: _PlanSpotlight(
                  plan: featuredPlan,
                  onStart: () => onStartPlan(featuredPlan))),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: _ChallengeSpotlight(
                  challenge: featuredChallenge,
                  completed: gamification.completedChallengeIds
                      .contains(featuredChallenge.id))),
          const SizedBox(width: 12),
          Expanded(
            child: LiquidGlassCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _CardLabel(
                        icon: Icons.restaurant, text: 'Recuperação'),
                    const SizedBox(height: 12),
                    const Text('Nutrição simples',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text('Proteína + hidratos + vegetais após o treino.',
                        style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                            height: 1.35)),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                          color: AppColors.amber.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(14)),
                      child: const Row(children: [
                        Icon(Icons.water_drop,
                            color: AppColors.amber, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                            child: Text(
                                'Bebe água em pequenos intervalos. Evita forçar excesso.',
                                style: TextStyle(
                                    color: AppColors.muted, fontSize: 11)))
                      ]),
                    ),
                  ]),
            ),
          ),
        ]),
      ],
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  final VoidCallback onStartWorkout;
  final int streak;
  const _DashboardHeader({required this.onStartWorkout, required this.streak});
  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Bom dia, atleta',
              style: TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 4),
          Text('Pronto para superar\no teu melhor?',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                  height: 0.98,
                  letterSpacing: -1.2)),
          const SizedBox(height: 8),
          Text(
              streak > 0
                  ? 'Sequência atual: $streak dias'
                  : 'Começa hoje a tua sequência',
              style: const TextStyle(
                  color: AppColors.mint,
                  fontWeight: FontWeight.w700,
                  fontSize: 12))
        ])),
        FilledButton.icon(
            onPressed: onStartWorkout,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Treinar'))
      ]);
}

class _MetricGrid extends StatelessWidget {
  final int weekReps;
  final int streak;
  final int level;
  final int hydrationMl;
  const _MetricGrid(
      {required this.weekReps,
      required this.streak,
      required this.level,
      required this.hydrationMl});
  @override
  Widget build(BuildContext context) => Row(children: [
        _MetricCard(
            icon: Icons.bolt,
            label: 'Esta semana',
            value: '$weekReps',
            suffix: ' reps'),
        const SizedBox(width: 8),
        _MetricCard(
            icon: Icons.local_fire_department,
            label: 'Sequência',
            value: '$streak',
            suffix: ' dias',
            accent: AppColors.amber),
        const SizedBox(width: 8),
        _MetricCard(
            icon: Icons.emoji_events,
            label: 'Nível',
            value: '$level',
            suffix: ' XP',
            accent: AppColors.amber),
        const SizedBox(width: 8),
        _MetricCard(
            icon: Icons.water_drop,
            label: 'Hidratação',
            value: '${(hydrationMl / 1000).toStringAsFixed(1)}',
            suffix: ' L'),
      ]);
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String suffix;
  final Color accent;
  const _MetricCard(
      {required this.icon,
      required this.label,
      required this.value,
      required this.suffix,
      this.accent = AppColors.mint});
  @override
  Widget build(BuildContext context) => Expanded(
        child: LiquidGlassCard(
          padding: const EdgeInsets.all(11),
          borderRadius: const BorderRadius.all(Radius.circular(17)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: accent, size: 18),
            const SizedBox(height: 8),
            Text(label,
                style: const TextStyle(color: AppColors.muted, fontSize: 10)),
            const SizedBox(height: 2),
            Text.rich(TextSpan(children: [
              TextSpan(
                  text: value,
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w900)),
              TextSpan(
                  text: suffix,
                  style: const TextStyle(color: AppColors.muted, fontSize: 10)),
            ])),
          ]),
        ),
      );
}

class _PlanSpotlight extends StatelessWidget {
  final TrainingPlan plan;
  final VoidCallback onStart;
  const _PlanSpotlight({required this.plan, required this.onStart});
  @override
  Widget build(BuildContext context) => LiquidGlassCard(
        tint: AppColors.mintStrong.withOpacity(0.22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _CardLabel(icon: Icons.trending_up, text: 'Plano recomendado'),
          const SizedBox(height: 13),
          Text(plan.level,
              style: const TextStyle(
                  color: AppColors.mint,
                  fontSize: 11,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(plan.title,
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900, height: 1.05)),
          const SizedBox(height: 8),
          Text(plan.focus,
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 12),
          SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                  onPressed: onStart, child: const Text('Abrir plano'))),
        ]),
      );
}

class _ChallengeSpotlight extends StatelessWidget {
  final PushUpChallenge challenge;
  final bool completed;
  const _ChallengeSpotlight({required this.challenge, required this.completed});
  @override
  Widget build(BuildContext context) => LiquidGlassCard(
      tint: AppColors.amber.withOpacity(0.10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _CardLabel(icon: Icons.flag_outlined, text: 'Desafio em foco'),
          const Spacer(),
          if (completed)
            const Icon(Icons.verified, color: AppColors.mint, size: 19)
        ]),
        const SizedBox(height: 13),
        Text(challenge.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text(challenge.subtitle,
            style: const TextStyle(
                color: AppColors.muted, fontSize: 12, height: 1.35)),
        const SizedBox(height: 12),
        Row(children: [
          const Icon(Icons.water_drop, color: AppColors.amber, size: 16),
          const SizedBox(width: 5),
          Expanded(
              child: Text(challenge.hydrationTip,
                  style: const TextStyle(color: AppColors.muted, fontSize: 10)))
        ]),
        const SizedBox(height: 12),
        LinearProgressIndicator(
            value: completed ? 1 : 0.24,
            minHeight: 7,
            borderRadius: BorderRadius.circular(8),
            backgroundColor: Colors.white10,
            valueColor: const AlwaysStoppedAnimation(AppColors.amber))
      ]));
}

class _CardLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _CardLabel({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, color: AppColors.mint, size: 17),
        const SizedBox(width: 7),
        Text(text,
            style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2))
      ]);
}

class _ActivityChartPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withOpacity(0.07)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++)
      canvas.drawLine(Offset(0, size.height * i / 4),
          Offset(size.width, size.height * i / 4), grid);
    final line = Paint()
      ..color = AppColors.mint
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = AppColors.mint.withOpacity(0.12)
      ..style = PaintingStyle.fill;
    final points = List.generate(
        9,
        (i) => Offset(size.width * i / 8,
            size.height * (0.72 - 0.18 * math.sin(i * 1.15) - (i / 8) * 0.23)));
    final path = Path()..moveTo(points.first.dx, size.height);
    for (final point in points) path.lineTo(point.dx, point.dy);
    path.lineTo(points.last.dx, size.height);
    path.close();
    canvas.drawPath(path, fill);
    final curve = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++)
      curve.lineTo(points[i].dx, points[i].dy);
    canvas.drawPath(curve, line);
    for (final point in points)
      canvas.drawCircle(point, 3.5, Paint()..color = AppColors.mint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
