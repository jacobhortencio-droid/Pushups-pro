import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _day(int offset) {
  final today = DateTime.now();
  return DateTime(today.year, today.month, today.day + offset);
}

String _date(int offset) => _day(offset).toIso8601String().substring(0, 10);

WorkoutRecord _record(int offset, int reps, {String suffix = ''}) =>
    WorkoutRecord(
      id: 'wk${offset}_$suffix',
      dateISO: _date(offset),
      routineName: 'Rotina',
      setsCompleted: [reps],
      totalReps: reps,
      durationSec: 10,
      bodyPart: 'queixo',
    );

Widget _app({
  List<WorkoutRecord> history = const [],
  List<TrainingPlan> plans = kTrainingPlans,
  List<PushUpChallenge> challenges = kPushUpChallenges,
  GamificationState? gamification,
  VoidCallback? onStart,
  ValueChanged<TrainingPlan>? onStartPlan,
}) =>
    MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: DashboardScreen(
          history: history,
          plans: plans,
          challenges: challenges,
          gamification: gamification ?? GamificationState(),
          onStartWorkout: onStart ?? () {},
          onStartPlan: onStartPlan ?? (_) {},
        ),
      ),
    );

void main() {
  testWidgets('mostra dados reais e permite consultar cada dia',
      (tester) async {
    final today = _day(0);
    await tester.pumpWidget(_app(
      history: [
        _record(0, 5),
        _record(0, 2, suffix: 'extra'),
        _record(-6, 4),
        _record(-7, 99),
        _record(1, 100),
        _record(-1, 0),
      ],
      gamification: GamificationState(
        xp: 270,
        streak: 3,
        lastActivityDate: _date(0),
      ),
    ));
    expect(find.text('Hoje já registaste: 7 flexões em 2 treinos.'),
        findsOneWidget);
    expect(find.text('Volume acumulado · 11 repetições'), findsOneWidget);
    expect(find.text('3 treinos · 2 dias ativos'), findsOneWidget);
    expect(find.text('Nível 2'), findsOneWidget);
    expect(find.text('Sequência ativa: 3 dias'), findsOneWidget);
    expect(find.text('20 / 250 XP para o próximo nível'), findsOneWidget);

    final details = find.text('Ver contagem por dia');
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(
        find.text('${today.day}/${today.month}: 7 repetições'), findsOneWidget);
  });

  testWidgets('usa ações distintas e abre o primeiro plano por concluir',
      (tester) async {
    final completed = kTrainingPlans.first;
    var starts = 0;
    TrainingPlan? selected;
    await tester.pumpWidget(_app(
      gamification: GamificationState(completedPlanIds: {completed.id}),
      onStart: () => starts++,
      onStartPlan: (value) => selected = value,
    ));

    await tester.tap(find.text('Treinar'));
    expect(starts, 1);
    final planAction = find.text('Iniciar treino do plano');
    await tester.scrollUntilVisible(planAction.hitTestable(), 150);
    await tester.pumpAndSettle();
    await tester.tap(planAction);
    expect(selected, kTrainingPlans[1]);
  });

  testWidgets('trata catálogo vazio e sequência expirada sem simular atividade',
      (tester) async {
    await tester.pumpWidget(_app(
      plans: const [],
      challenges: const [],
      gamification: GamificationState(streak: 9, lastActivityDate: _date(-4)),
    ));
    expect(find.textContaining('Ainda não há treinos neste período'),
        findsOneWidget);
    expect(find.text('Sem sequência ativa'), findsOneWidget);
    expect(find.text('Próxima etapa'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mostra até o desafio num ecrã de 320 px com texto a 200%',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_app(history: [_record(0, 15)]));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      final challenge = find.text(kPushUpChallenges.first.title);
      await tester.scrollUntilVisible(challenge.hitTestable(), 160);
      await tester.pumpAndSettle();
      expect(challenge, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
