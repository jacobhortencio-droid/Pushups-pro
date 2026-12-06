import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/screens/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 12, 6);

DateTime _day(int offset) {
  final today = _today;
  return DateTime(today.year, today.month, today.day + offset);
}

String _date(int offset) => _day(offset).toIso8601String().substring(0, 10);

WorkoutRecord _record(
  int offset,
  int reps, {
  String suffix = '',
  String? date,
}) =>
    WorkoutRecord(
      id: 'wk${offset}_$suffix',
      dateISO: date ?? _date(offset),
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
  FoundationEnrollment? foundation,
  VoidCallback? onOpenFoundation,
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
          clock: () => _today,
          foundation: foundation,
          onOpenFoundation: onOpenFoundation,
        ),
      ),
    );

void main() {
  testWidgets('mostra dados reais e permite consultar cada dia', (
    tester,
  ) async {
    final today = _day(0);
    await tester.pumpWidget(
      _app(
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
      ),
    );
    expect(
      find.text('Hoje já registaste: 7 flexões em 2 treinos.'),
      findsOneWidget,
    );
    expect(find.text('Volume acumulado · 11 repetições'), findsOneWidget);
    expect(
      find.text('Face aos 7 dias anteriores: 88 repetições a menos.'),
      findsOneWidget,
    );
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
      find.text('${today.day}/${today.month}: 7 repetições'),
      findsOneWidget,
    );
  });

  testWidgets('Hoje distingue sessão disponível de recuperação do plano',
      (tester) async {
    var opened = false;
    final first = FoundationEnrollment.create(_today, false);
    await tester.pumpWidget(
        _app(foundation: first, onOpenFoundation: () => opened = true));
    await tester.pumpAndSettle();
    final action = find.text('Abrir sessão do plano');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    expect(opened, isTrue);
    final routine = first.nextRoutine()!;
    final after = first.credit(
        routine: routine, dateISO: _date(0), setsCompleted: routine.sets);
    await tester.pumpWidget(_app(foundation: after, onOpenFoundation: () {}));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Recuperação · próxima sessão:'), findsOneWidget);
    expect(find.text('Abrir sessão do plano'), findsNothing);
  });

  testWidgets('usa ações distintas e abre o primeiro plano por concluir', (
    tester,
  ) async {
    final completed = kTrainingPlans.first;
    var starts = 0;
    TrainingPlan? selected;
    await tester.pumpWidget(
      _app(
        gamification: GamificationState(completedPlanIds: {completed.id}),
        onStart: () => starts++,
        onStartPlan: (value) => selected = value,
      ),
    );

    await tester.tap(find.text('Treinar'));
    expect(starts, 1);
    final planAction = find.text('Iniciar treino do plano');
    await tester.scrollUntilVisible(planAction.hitTestable(), 150);
    await tester.pumpAndSettle();
    await tester.tap(planAction);
    expect(selected, kTrainingPlans[1]);
    expect(find.text('1 de 5 planos concluídos'), findsOneWidget);
  });

  testWidgets(
    'trata catálogo vazio e sequência expirada sem simular atividade',
    (tester) async {
      await tester.pumpWidget(
        _app(
          plans: const [],
          challenges: const [],
          gamification: GamificationState(
            streak: 9,
            lastActivityDate: _date(-4),
          ),
        ),
      );
      expect(
        find.textContaining('Ainda não há treinos neste período'),
        findsOneWidget,
      );
      expect(find.text('Sem sequência ativa'), findsOneWidget);
      expect(find.text('Próxima etapa'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('resume o dia anterior real sem depender da ordem do histórico', (
    tester,
  ) async {
    final recent = _day(-2);
    await tester.pumpWidget(
      _app(
        history: [
          _record(-7, 30),
          _record(-2, 3),
          _record(1, 99),
          _record(-1, 0),
          _record(-2, 7, suffix: 'extra'),
          _record(-3, 11),
          _record(-2, 100, suffix: 'invalid', date: '2026-11-31'),
          _record(-13, 5),
          _record(-14, 1000),
        ],
      ),
    );
    expect(
      find.text('Ainda não registaste nenhum treino hoje.'),
      findsOneWidget,
    );
    expect(find.text('Último dia de treino antes de hoje'), findsOneWidget);
    expect(
      find.text(
        '${recent.day}/${recent.month}/${recent.year} · 10 repetições · 2 treinos',
      ),
      findsOneWidget,
    );
    final trend = find.text(
      'Face aos 7 dias anteriores: 14 repetições a menos.',
    );
    await tester.scrollUntilVisible(trend, 140);
    expect(trend, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('apresenta o treino inicial e um caminho para repetir um plano', (
    tester,
  ) async {
    final plan = kTrainingPlans.first;
    TrainingPlan? selected;
    await tester.pumpWidget(
      _app(
        plans: [plan],
        challenges: [],
        gamification: GamificationState(completedPlanIds: {plan.id, 'unknown'}),
        onStartPlan: (value) => selected = value,
      ),
    );
    expect(
      find.text('Abre o treino e escolhe a contagem manual ou pela câmara.'),
      findsOneWidget,
    );
    final repeat = find.text('Repetir treino do plano');
    await tester.scrollUntilVisible(repeat.hitTestable(), 140);
    await tester.pumpAndSettle();
    expect(find.text('1 de 1 plano concluído'), findsOneWidget);
    await tester.tap(repeat);
    expect(selected, same(plan));
  });

  testWidgets('mostra até o desafio num ecrã de 320 px com texto a 200%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _app(history: [_record(0, 15), _record(-1, 1), _record(-7, 20)]),
      );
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
