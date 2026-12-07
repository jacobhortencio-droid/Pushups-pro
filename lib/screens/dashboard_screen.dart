import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/dashboard_energy_artwork.dart';
import '../models/workout_models.dart';
import '../models/foundation_plan.dart';

class DashboardScreen extends StatelessWidget {
  final List<WorkoutRecord> history;
  final List<TrainingPlan> plans;
  final List<PushUpChallenge> challenges;
  final GamificationState gamification;
  final VoidCallback onStartWorkout;
  final String workoutActionLabel;
  final ValueChanged<TrainingPlan> onStartPlan;
  final DateTime Function()? clock;
  final FoundationEnrollment? foundation;
  final VoidCallback? onOpenFoundation;

  const DashboardScreen({
    super.key,
    required this.history,
    required this.plans,
    required this.challenges,
    required this.gamification,
    required this.onStartWorkout,
    this.workoutActionLabel = 'Treinar',
    required this.onStartPlan,
    this.clock,
    this.foundation,
    this.onOpenFoundation,
  });

  @override
  Widget build(BuildContext context) {
    final now = (clock?.call() ?? DateTime.now()).toLocal();
    final todayKey = _dayKey(now);
    final days = List.generate(
      7,
      (i) => DateTime(now.year, now.month, now.day - 6 + i),
    );
    final dayIndex = {
      for (var i = 0; i < days.length; i++) _dayKey(days[i]): i,
    };
    final previousDays = {
      for (var i = 13; i >= 7; i--)
        _dayKey(DateTime(now.year, now.month, now.day - i)),
    };
    final dailyReps = List<int>.filled(7, 0);
    final dailySessions = List<int>.filled(7, 0);
    var previousReps = 0;
    String? latestPriorKey;
    DateTime? latestPrior;
    var latestPriorReps = 0;
    var latestPriorSessions = 0;
    for (final record in history) {
      final key = record.dateISO;
      if (record.totalReps <= 0 ||
          key.length != 10 ||
          key.compareTo(todayKey) > 0) {
        continue;
      }

      final index = dayIndex[key];
      if (index != null) {
        dailyReps[index] += record.totalReps;
        dailySessions[index]++;
      } else if (previousDays.contains(key)) {
        previousReps += record.totalReps;
      }

      if (key == todayKey) continue;
      if (latestPriorKey == null || key.compareTo(latestPriorKey) > 0) {
        // Parse only dates that could become the latest entry. Window totals
        // already use exact canonical dates, so this stays a single scan.
        final date = DateTime.tryParse(key);
        if (date == null || _dayKey(date) != key) continue;
        latestPriorKey = key;
        latestPrior = date;
        latestPriorReps = 0;
        latestPriorSessions = 0;
      }
      if (key == latestPriorKey) {
        latestPriorReps += record.totalReps;
        latestPriorSessions++;
      }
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
    final completedPlans = plans
        .where((plan) => gamification.completedPlanIds.contains(plan.id))
        .length;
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
              compactArtwork: largeText || constraints.maxWidth < 360,
              prioritizeAction: largeText,
              repsToday: dailyReps.last,
              sessionsToday: dailySessions.last,
              latestPrior: latestPrior,
              latestPriorReps: latestPriorReps,
              latestPriorSessions: latestPriorSessions,
              onStartWorkout: onStartWorkout,
              workoutActionLabel: workoutActionLabel,
            ),
            const SizedBox(height: 18),
            if (foundation != null && onOpenFoundation != null) ...[
              _ScheduledSession(
                  today: now, plan: foundation!, onOpen: onOpenFoundation!),
              const SizedBox(height: 18),
            ],
            _ResponsivePair(
              wide: wide,
              primary: _WeekPanel(
                days: days,
                dailyReps: dailyReps,
                previousReps: previousReps,
                sessions: dailySessions.fold<int>(
                  0,
                  (sum, value) => sum + value,
                ),
              ),
              secondary: _LevelPanel(
                gamification: gamification,
                activeStreak: activeStreak,
              ),
            ),
            if (featuredPlan != null || featuredChallenge != null) ...[
              const SizedBox(height: 26),
              _Heading('Próxima etapa', Theme.of(context).textTheme.titleLarge),
              if (plans.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '$completedPlans de ${plans.length} ${plans.length == 1 ? 'plano concluído' : 'planos concluídos'}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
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

class _ScheduledSession extends StatelessWidget {
  final DateTime today;
  final FoundationEnrollment plan;
  final VoidCallback onOpen;

  const _ScheduledSession({
    required this.today,
    required this.plan,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final next = plan.nextDate;
    final onTrack =
        next != null && !FoundationEnrollment.day(today).isBefore(next);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.fieldOutline),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('O MEU PLANO',
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: AppColors.violet)),
          const SizedBox(height: 5),
          Text('Fundação Técnica',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 5),
          Text(
            next == null
                ? 'Plano concluído: ${plan.completedCount} sessões.'
                : onTrack
                    ? 'Sessão ${plan.completedCount + 1} de ${FoundationEnrollment.sessionCount} disponível.'
                    : plan.completedCount > 0
                        ? 'Recuperação · próxima sessão: ${next.day}/${next.month}.'
                        : 'Primeira sessão: ${next.day}/${next.month}.',
          ),
          TextButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.event_available_outlined),
            label: Text(
                onTrack ? 'Abrir sessão do plano' : 'Ver calendário do plano'),
          ),
        ],
      ),
    );
  }
}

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
  final bool compactArtwork;
  final bool prioritizeAction;
  final int repsToday;
  final int sessionsToday;
  final DateTime? latestPrior;
  final int latestPriorReps;
  final int latestPriorSessions;
  final VoidCallback onStartWorkout;
  final String workoutActionLabel;

  const _TrainingHero({
    required this.wide,
    required this.compactArtwork,
    required this.prioritizeAction,
    required this.repsToday,
    required this.sessionsToday,
    required this.latestPrior,
    required this.latestPriorReps,
    required this.latestPriorSessions,
    required this.onStartWorkout,
    required this.workoutActionLabel,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final prior = latestPrior;
    final action = SizedBox(
      width: wide ? null : double.infinity,
      child: FilledButton.icon(
        onPressed: onStartWorkout,
        icon: const Icon(Icons.bolt_rounded),
        label: Text(workoutActionLabel, textAlign: TextAlign.center),
      ),
    );
    final copy = Padding(
      padding: const EdgeInsets.fromLTRB(22, 19, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (prioritizeAction) ...[
            action,
            const SizedBox(height: 12),
          ],
          const _Eyebrow(
            'O teu treino de hoje',
            Icons.bolt_rounded,
            AppColors.mint,
          ),
          const SizedBox(height: 9),
          _Heading(
            sessionsToday == 0 ? 'Bora ganhar força.' : 'O ritmo é teu.',
            text.displaySmall?.copyWith(height: 0.98, color: AppColors.text),
          ),
          const SizedBox(height: 9),
          Text(
            sessionsToday == 0
                ? latestPrior == null
                    ? 'Abre o treino e escolhe a contagem manual ou pela câmara.'
                    : 'Ainda não registaste nenhum treino hoje.'
                : 'Hoje já registaste: $repsToday ${repsToday == 1 ? 'flexão' : 'flexões'} em ${_sessions(sessionsToday)}.',
            style: text.bodyLarge?.copyWith(color: AppColors.muted),
          ),
          if (!prioritizeAction) ...[
            const SizedBox(height: 17),
            action,
          ],
          if (prior != null) ...[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Último dia de treino antes de hoje',
                      style: text.labelMedium?.copyWith(color: AppColors.mint),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${prior.day}/${prior.month}/${prior.year}'
                      ' · ${_reps(latestPriorReps)} · ${_sessions(latestPriorSessions)}',
                      style: text.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    final artwork = DashboardEnergyArtwork(
      key: const ValueKey('dashboard-energy-artwork'),
      repsToday: repsToday,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.fieldOutline),
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF292333), Color(0xFF18171D)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(29),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 6, child: copy),
                    Expanded(
                      flex: 5,
                      child: SizedBox(height: 258, child: artwork),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (prioritizeAction) copy,
                    SizedBox(
                      height: compactArtwork ? 125 : 184,
                      child: artwork,
                    ),
                    if (!prioritizeAction) copy,
                  ],
                ),
        ),
      ),
    );
  }
}

String _sessions(int count) => '$count ${count == 1 ? 'treino' : 'treinos'}';

String _reps(int count) => '$count ${count == 1 ? 'repetição' : 'repetições'}';

class _WeekPanel extends StatelessWidget {
  final List<DateTime> days;
  final List<int> dailyReps;
  final int sessions;
  final int previousReps;

  const _WeekPanel({
    required this.days,
    required this.dailyReps,
    required this.sessions,
    required this.previousReps,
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
            'Ritmo de treino',
            Icons.show_chart_rounded,
            AppColors.mint,
          ),
          const SizedBox(height: 8),
          _Heading('Atividade dos últimos 7 dias', theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (total == 0)
            Text(
              previousReps > 0
                  ? 'Ainda não há treinos neste período. Nos 7 dias anteriores: ${_reps(previousReps)}.'
                  : 'Ainda não há treinos neste período. Regista um treino para veres a tua atividade.',
              style: const TextStyle(color: AppColors.muted),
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
            if (previousReps > 0) ...[
              const SizedBox(height: 5),
              Text(
                _comparison(total, previousReps),
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: SizedBox(
                height: 92,
                width: double.infinity,
                child: _ActivityBars(dailyReps: dailyReps),
              ),
            ),
            if (showDayLabels)
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (final day in days)
                      Expanded(
                        child: Center(
                          child: Text(
                            '${day.day}',
                            style: theme.textTheme.bodySmall,
                          ),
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

String _comparison(int total, int previous) {
  final delta = total - previous;
  final direction = delta > 0 ? 'a mais' : 'a menos';
  final variation =
      delta == 0 ? 'mesmo volume' : '${_reps(delta.abs())} $direction';
  return 'Face aos 7 dias anteriores: $variation.';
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
            _Heading(
              'Nível ${gamification.level}',
              Theme.of(context).textTheme.headlineSmall,
            ),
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
        accent: AppColors.violet,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Eyebrow(
              completed ? 'Plano já concluído' : 'Plano por concluir',
              Icons.layers_outlined,
              AppColors.violet,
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
              label: Text(
                completed
                    ? 'Repetir treino do plano'
                    : 'Iniciar treino do plano',
              ),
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
        accent: AppColors.amber,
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
            Text(
              challenge.subtitle,
              style: const TextStyle(color: AppColors.muted),
            ),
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
  final Color? accent;

  const _Panel({required this.child, this.accent});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.line),
          borderRadius: BorderRadius.circular(24),
          gradient: accent == null
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(
                      accent!.withValues(alpha: 0.12),
                      AppColors.surface,
                    ),
                    AppColors.surface,
                  ],
                ),
        ),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );
}

class _ActivityBars extends StatelessWidget {
  final List<int> dailyReps;

  const _ActivityBars({required this.dailyReps});

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (reducedMotion) {
      return CustomPaint(painter: _ActivityChartPainter(dailyReps, 1));
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(dailyReps.join('/')),
      duration: const Duration(milliseconds: 440),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      builder: (context, fraction, _) =>
          CustomPaint(painter: _ActivityChartPainter(dailyReps, fraction)),
    );
  }
}

class _ActivityChartPainter extends CustomPainter {
  final List<int> dailyReps;
  final double fraction;

  _ActivityChartPainter(this.dailyReps, this.fraction);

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
      final h = (size.height - 4) * dailyReps[i] / highest * fraction;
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
      oldDelegate.fraction != fraction ||
      !listEquals(oldDelegate.dailyReps, dailyReps);
}
