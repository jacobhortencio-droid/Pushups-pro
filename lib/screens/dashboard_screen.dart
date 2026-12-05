import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/workout_models.dart';

class DashboardScreen extends StatelessWidget {
  final List<WorkoutRecord> history;
  final List<TrainingPlan> plans;
  final List<PushUpChallenge> challenges;
  final GamificationState gamification;
  final VoidCallback onStartWorkout;
  final ValueChanged<TrainingPlan> onStartPlan;

  const DashboardScreen({
    super.key,
    required this.history,
    required this.plans,
    required this.challenges,
    required this.gamification,
    required this.onStartWorkout,
    required this.onStartPlan,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = List.generate(
      7,
      (i) => DateTime(now.year, now.month, now.day - 6 + i),
    );
    final dayIndex = {
      for (var i = 0; i < days.length; i++) _dayKey(days[i]): i,
    };
    final dailyReps = List<int>.filled(7, 0);
    final dailySessions = List<int>.filled(7, 0);
    for (final record in history) {
      final index = dayIndex[record.dateISO];
      if (index == null || record.totalReps <= 0) continue;
      dailyReps[index] += record.totalReps;
      dailySessions[index]++;
    }

    final nextPlan = _firstPending(
      plans,
      (plan) => gamification.completedPlanIds.contains(plan.id),
    );
    final nextChallenge = _firstPending(
      challenges,
      (challenge) => gamification.completedChallengeIds.contains(challenge.id),
    );
    final featuredPlan = nextPlan ?? (plans.isEmpty ? null : plans.last);
    final featuredChallenge =
        nextChallenge ?? (challenges.isEmpty ? null : challenges.first);
    final todayKey = _dayKey(days.last);
    final yesterdayKey = _dayKey(days[5]);
    final lastActivity = gamification.lastActivityDate;
    final activeStreak =
        lastActivity == todayKey || lastActivity == yesterdayKey
            ? gamification.streak
            : 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
        // Keep text and navigation viable even on compact phones at high scale.
        final wide = constraints.maxWidth >= 760 && !largeText;
        final padding = constraints.maxWidth < 360 ? 14.0 : 22.0;
        final horizontal =
            padding + (math.max(0, constraints.maxWidth - 1110) / 2);
        return ListView(
          key: const PageStorageKey('flexoes-pro-dashboard'),
          padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 32),
          children: [
            _TrainingHero(
              wide: wide,
              repsToday: dailyReps.last,
              sessionsToday: dailySessions.last,
              onStartWorkout: onStartWorkout,
            ),
            const SizedBox(height: 18),
            _ResponsivePair(
              wide: wide,
              primary: _WeekPanel(
                days: days,
                dailyReps: dailyReps,
                sessions:
                    dailySessions.fold<int>(0, (sum, value) => sum + value),
              ),
              secondary: _LevelPanel(
                gamification: gamification,
                activeStreak: activeStreak,
              ),
            ),
            if (featuredPlan != null || featuredChallenge != null) ...[
              const SizedBox(height: 26),
              _Heading('Próxima etapa', Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              if (featuredPlan != null && featuredChallenge != null)
                _ResponsivePair(
                  wide: wide,
                  primary: _PlanPanel(
                    plan: featuredPlan,
                    completed: nextPlan == null,
                    onStart: () => onStartPlan(featuredPlan),
                  ),
                  secondary: _ChallengePanel(
                    challenge: featuredChallenge,
                    completed: nextChallenge == null,
                  ),
                )
              else if (featuredPlan != null)
                _PlanPanel(
                  plan: featuredPlan,
                  completed: nextPlan == null,
                  onStart: () => onStartPlan(featuredPlan),
                )
              else
                _ChallengePanel(
                  challenge: featuredChallenge!,
                  completed: nextChallenge == null,
                ),
            ],
          ],
        );
      },
    );
  }
}

T? _firstPending<T>(List<T> items, bool Function(T) isDone) {
  for (final item in items) {
    if (!isDone(item)) return item;
  }
  return null;
}

String _dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

class _ResponsivePair extends StatelessWidget {
  final bool wide;
  final Widget primary;
  final Widget secondary;

  const _ResponsivePair({
    required this.wide,
    required this.primary,
    required this.secondary,
  });

  @override
  Widget build(BuildContext context) => wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: primary),
            const SizedBox(width: 14),
            Expanded(flex: 4, child: secondary),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [primary, const SizedBox(height: 12), secondary],
        );
}

class _TrainingHero extends StatelessWidget {
  final bool wide;
  final int repsToday;
  final int sessionsToday;
  final VoidCallback onStartWorkout;

  const _TrainingHero({
    required this.wide,
    required this.repsToday,
    required this.sessionsToday,
    required this.onStartWorkout,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final showCompactGlyph = !wide &&
        MediaQuery.sizeOf(context).width >= 380 &&
        MediaQuery.textScalerOf(context).scale(14) <= 17.5;
    final start = FilledButton.icon(
      onPressed: onStartWorkout,
      icon: const Icon(Icons.play_arrow_rounded),
      label: const Text('Treinar'),
    );
    return _Panel(
      highlight: true,
      child: Stack(
        children: [
          if (wide)
            Positioned.fill(
              right: 0,
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _glyph(255, 180),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(right: wide ? 278 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Eyebrow('O teu treino de hoje', Icons.adjust_rounded,
                    AppColors.mint),
                const SizedBox(height: 10),
                _Heading(
                  'Treina com intenção.',
                  text.displaySmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Text(
                  sessionsToday == 0
                      ? 'O próximo treino começa com uma flexão.'
                      : 'Hoje já registaste: $repsToday ${repsToday == 1 ? 'flexão' : 'flexões'} em ${_sessions(sessionsToday)}.',
                  style: text.bodyLarge?.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: 20),
                if (showCompactGlyph)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      start,
                      const SizedBox(width: 8),
                      ExcludeSemantics(child: _glyph(89, 62)),
                    ],
                  )
                else
                  start,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _glyph(double width, double height) => SizedBox(
        width: width,
        height: height,
        child: FittedBox(
          child: SizedBox(
            width: 255,
            height: 180,
            child: CustomPaint(painter: _TrainingGlyph()),
          ),
        ),
      );
}

String _sessions(int count) => '$count ${count == 1 ? 'treino' : 'treinos'}';

class _WeekPanel extends StatelessWidget {
  final List<DateTime> days;
  final List<int> dailyReps;
  final int sessions;

  const _WeekPanel({
    required this.days,
    required this.dailyReps,
    required this.sessions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = dailyReps.fold<int>(0, (sum, reps) => sum + reps);
    final activeDays = dailyReps.where((reps) => reps > 0).length;
    final showDayLabels = MediaQuery.textScalerOf(context).scale(12) <= 18;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Eyebrow(
              'Ritmo de treino', Icons.show_chart_rounded, AppColors.mint),
          const SizedBox(height: 8),
          _Heading('Atividade dos últimos 7 dias', theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (total == 0)
            const Text(
              'Ainda não há treinos neste período. Regista um treino para veres a tua atividade.',
              style: TextStyle(color: AppColors.muted),
            )
          else ...[
            Text(
              'Volume acumulado · $total ${total == 1 ? 'repetição' : 'repetições'}',
            ),
            const SizedBox(height: 4),
            Text(
              '${_sessions(sessions)} · $activeDays ${activeDays == 1 ? 'dia ativo' : 'dias ativos'}',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: SizedBox(
                height: 92,
                width: double.infinity,
                child: CustomPaint(painter: _ActivityChartPainter(dailyReps)),
              ),
            ),
            if (showDayLabels)
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (final day in days)
                      Expanded(
                        child: Center(
                          child: Text('${day.day}',
                              style: theme.textTheme.bodySmall),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            ExpansionTile(
              key: const PageStorageKey('weekly-repetitions-details'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              title: const Text('Ver contagem por dia'),
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                for (var i = 0; i < days.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '${days[i].day}/${days[i].month}: ${dailyReps[i]} ${dailyReps[i] == 1 ? 'repetição' : 'repetições'}',
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LevelPanel extends StatelessWidget {
  final GamificationState gamification;
  final int activeStreak;

  const _LevelPanel({required this.gamification, required this.activeStreak});

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Eyebrow('Evolução', Icons.bolt_rounded, AppColors.amber),
            const SizedBox(height: 8),
            _Heading('Nível ${gamification.level}',
                Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              activeStreak == 0
                  ? 'Sem sequência ativa'
                  : 'Sequência ativa: $activeStreak ${activeStreak == 1 ? 'dia' : 'dias'}',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: gamification.levelProgress.clamp(0.0, 1.0),
              semanticsLabel: 'Progresso para o próximo nível',
            ),
            const SizedBox(height: 8),
            Text(
                '${gamification.currentLevelXp} / 250 XP para o próximo nível'),
          ],
        ),
      );
}

class _PlanPanel extends StatelessWidget {
  final TrainingPlan plan;
  final bool completed;
  final VoidCallback onStart;

  const _PlanPanel({
    required this.plan,
    required this.completed,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Eyebrow(
              completed ? 'Plano já concluído' : 'Plano por concluir',
              Icons.layers_outlined,
              AppColors.mint,
            ),
            const SizedBox(height: 8),
            _Heading(plan.title, Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(plan.focus, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 10),
            Text(
              '${plan.weeks} ${plan.weeks == 1 ? 'semana' : 'semanas'} · ${plan.level}',
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: onStart,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Iniciar treino do plano'),
            ),
          ],
        ),
      );
}

class _ChallengePanel extends StatelessWidget {
  final PushUpChallenge challenge;
  final bool completed;

  const _ChallengePanel({required this.challenge, required this.completed});

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Eyebrow(
              completed ? 'Desafio já concluído' : 'Desafio em foco',
              completed ? Icons.verified_outlined : Icons.flag_outlined,
              AppColors.amber,
            ),
            const SizedBox(height: 8),
            _Heading(challenge.title, Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(challenge.subtitle,
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 10),
            Text('Meta: ${challenge.target}'),
          ],
        ),
      );
}

class _Heading extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const _Heading(this.text, this.style);

  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(text, style: style));
}

class _Eyebrow extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;

  const _Eyebrow(this.text, this.icon, this.color);

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, color: color, size: 17),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
}

class _Panel extends StatelessWidget {
  final Widget child;
  final bool highlight;

  const _Panel({required this.child, this.highlight = false});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: highlight ? AppColors.field : AppColors.surface,
          border: Border.all(
            color: highlight ? AppColors.fieldOutline : AppColors.line,
          ),
          borderRadius: BorderRadius.circular(highlight ? 26 : 20),
          gradient: highlight
              ? const LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [AppColors.ink, AppColors.field],
                )
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.all(highlight ? 20 : 16),
          child: child,
        ),
      );
}

class _TrainingGlyph extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final grid = Paint()
      ..color = AppColors.mint.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    for (var x = 18.0; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, 12), Offset(x, size.height - 12), grid);
    }
    for (var y = 18.0; y < size.height; y += 18) {
      canvas.drawLine(Offset(6, y), Offset(size.width - 6, y), grid);
    }
    canvas.save();
    canvas.clipRect(bounds);
    const feet = Offset(25, 137);
    const hips = Offset(112, 105);
    const shoulders = Offset(184, 81);
    const elbow = Offset(166, 109);
    const hand = Offset(185, 137);
    const neck = Offset(199, 85);
    const head = Offset(210, 79);
    final path = Path()
      ..moveTo(feet.dx, feet.dy)
      ..lineTo(hips.dx, hips.dy)
      ..lineTo(shoulders.dx, shoulders.dy)
      ..lineTo(neck.dx, neck.dy)
      ..moveTo(shoulders.dx, shoulders.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(hand.dx, hand.dy);
    final rail = Paint()
      ..color = AppColors.mint.withValues(alpha: 0.46)
      ..strokeWidth = 2;
    final figure = Paint()
      ..color = AppColors.mint
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(12, 145), const Offset(238, 145), rail);
    canvas.drawPath(path, figure);
    canvas.drawCircle(head, 9, figure);
    final joint = Paint()..color = AppColors.mint;
    for (final point in [feet, hips, shoulders, elbow, hand]) {
      canvas.drawCircle(point, 3.5, joint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TrainingGlyph oldDelegate) => false;
}

class _ActivityChartPainter extends CustomPainter {
  final List<int> dailyReps;

  _ActivityChartPainter(this.dailyReps);

  @override
  void paint(Canvas canvas, Size size) {
    final highest = dailyReps.reduce(math.max);
    if (highest == 0) return;
    final grid = Paint()..color = AppColors.line;
    for (var i = 1; i <= 4; i++) {
      final y = (size.height - 1) * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final cell = size.width / dailyReps.length;
    for (var i = 0; i < dailyReps.length; i++) {
      final h = (size.height - 4) * dailyReps[i] / highest;
      if (h == 0) continue;
      final bar = Paint()
        ..color =
            i == dailyReps.length - 1 ? AppColors.mint : AppColors.mintStrong;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cell * (i + 0.24), size.height - h, cell * 0.52, h),
          const Radius.circular(5),
        ),
        bar,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ActivityChartPainter oldDelegate) =>
      !listEquals(oldDelegate.dailyReps, dailyReps);
}
