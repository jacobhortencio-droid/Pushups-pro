import 'dart:convert';

import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/training_backup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> showHome(WidgetTester tester) async {
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planos'));
    await tester.pumpAndSettle();
  }

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(450, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
      await tester.pump();
    }
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('tempo conta a rotina guardada, nunca uma descida medida',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final today = DateTime.now();
    final day = WorkoutAttribution.dayOf(today);
    const preset = PushUpChallenge.tempoRoutine;
    WorkoutRecord workout(
      String id, {
      String? routineId,
      String? date,
      List<int> sets = const [5, 5, 5],
      List<int> targets = const [5, 5, 5],
      int total = 15,
    }) {
      final start = DateTime.parse('${date ?? day}T12:00:00Z');
      return WorkoutRecord(
        id: id,
        dateISO: date ?? day,
        routineName: preset.name,
        setsCompleted: sets,
        totalReps: total,
        durationSec: 90,
        bodyPart: 'queixo',
        attribution: WorkoutAttribution(
          startedAtUtc: start,
          localDay: date ?? day,
          offsetMinutes: 0,
          routineId: routineId ?? preset.id,
          targetSets: targets,
          configuredMode: CountingMode.manual,
          effectiveMode: EffectiveCountingMode.manual,
          bodyPart: BodyPartTarget.queixo,
          routineRestSeconds: 60,
        ),
      );
    }

    final future = WorkoutAttribution.dayOf(
        DateTime(today.year, today.month, today.day + 2));
    final history = TrainingBackup.decode(TrainingBackup.encode([
      for (var index = 0; index < 4; index++) workout('tempo-$index'),
      workout('tempo-0'),
      workout('nome igual', routineId: 'free'),
      workout('parcial', sets: [5, 5], total: 10),
      workout('meta alterada', targets: [5, 5, 6]),
      workout('total inválido', total: 14),
      workout('futuro', date: future),
    ]));
    final storage = StorageService();
    await storage.saveTrainingState(TrainingState(
      history: history,
      natalDone: {'5_manha': true},
      gamification: GamificationState(xp: 20),
    ));
    final card = find.byKey(const ValueKey(PushUpChallenge.tempoControlId));
    final claim = find.descendant(
      of: card,
      matching: find.widgetWithText(OutlinedButton, 'Concluir desafio'),
    );
    Future<void> showChallenge() async {
      await tester.scrollUntilVisible(find.text('Desafios pessoais'), 200);
      if (card.evaluate().isEmpty) {
        await tap(tester, find.text('Desafios pessoais'));
      }
      await tester.scrollUntilVisible(card, 200);
    }

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: HomeShell(workoutClock: tester.binding.clock.now),
    ));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Planos'));
    await showChallenge();
    expect(find.text('4 de 5 sessões completas'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(claim).onPressed, isNull);
    await tap(tester, find.text('Treinar ritmo'));
    expect(find.text(preset.description), findsOneWidget);
    for (var set = 0; set < 3; set++) {
      for (var rep = 0; rep < 5; rep++) {
        await tap(tester, find.text('+1 flexão'));
        await tester.pump(const Duration(milliseconds: 650));
      }
      if (set < 2) await tap(tester, find.text('Pular Pausa'));
    }

    final saved = await storage.loadTrainingState();
    expect(saved.history.first.attribution?.routineId, preset.id);
    expect(saved.history.first.setsCompleted, [5, 5, 5]);
    expect(saved.gamification.completedChallengeIds, isEmpty);
    await tap(tester, find.text('Planos'));
    await showChallenge();
    expect(find.text('5 de 5 sessões completas'), findsOneWidget);
    final submit = tester.widget<OutlinedButton>(claim).onPressed!;
    submit();
    submit();
    await tester.pumpAndSettle();
    final claimed = await storage.loadTrainingState();
    expect(claimed.gamification.xp, saved.gamification.xp + 100);
    expect(claimed.gamification.completedChallengeIds,
        {PushUpChallenge.tempoControlId});
    expect(claimed.natalDone, {'5_manha': true});
  });

  testWidgets('pirâmide exige as cinco séries no mesmo treino por ordem',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final today = DateTime.now();
    final day = WorkoutAttribution.dayOf(today);
    WorkoutRecord workout(String id, List<int> sets,
            {int? total, String? date}) =>
        WorkoutRecord(
          id: id,
          dateISO: date ?? day,
          routineName: 'Treino $id',
          setsCompleted: sets,
          totalReps: total ?? sets.fold(0, (sum, reps) => sum + reps),
          durationSec: 60,
          bodyPart: 'queixo',
        );
    final history = [
      workout('primeira metade', [10, 15, 20]),
      workout('segunda metade', [15, 10]),
      workout('fora de ordem', [10, 15, 10, 15, 20]),
      workout('total inconsistente', PushUpChallenge.pyramidSets, total: 71),
      workout('sexta série', [...PushUpChallenge.pyramidSets, 5]),
      workout('data futura', PushUpChallenge.pyramidSets,
          date: WorkoutAttribution.dayOf(
              DateTime(today.year, today.month, today.day + 2))),
    ];
    expect(PushUpChallenge.bestRecordedPyramid(history, today: today), 3);
    expect(kDefaultRoutines.firstWhere((r) => r.id == 'pyramid').sets,
        PushUpChallenge.pyramidSets);

    final storage = StorageService();
    final state = TrainingState(
      history: history,
      natalDone: {'5_manha': true},
      gamification: GamificationState(xp: 40),
    );
    final card = find.byKey(const ValueKey(PushUpChallenge.pyramidPeakId));
    final claim = find.descendant(
        of: card,
        matching: find.widgetWithText(OutlinedButton, 'Concluir desafio'));
    Future<void> showChallenge() async {
      await showHome(tester);
      await tester.scrollUntilVisible(find.text('Desafios pessoais'), 220);
      await tap(tester, find.text('Desafios pessoais'));
      await tester.scrollUntilVisible(card, 220);
    }

    await storage.saveTrainingState(state);
    await showChallenge();
    expect(find.text('Melhor treino: 3 de 5 séries por ordem'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(claim).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());

    history.add(workout('pirâmide completa', PushUpChallenge.pyramidSets));
    await storage.saveTrainingState(state);
    await showChallenge();
    expect(find.text('Melhor treino: 5 de 5 séries por ordem'), findsOneWidget);
    final claimOnce = tester.widget<OutlinedButton>(claim).onPressed!;
    claimOnce();
    claimOnce();
    await tester.pumpAndSettle();
    final saved = await storage.loadTrainingState();
    expect(saved.gamification.completedChallengeIds,
        {PushUpChallenge.pyramidPeakId});
    expect(saved.gamification.xp, 140);
    expect(saved.natalDone, {'5_manha': true});
  });

  testWidgets('meta semanal usa segunda a domingo e recompensa uma vez', (
    tester,
  ) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    WorkoutRecord workout(String id, String day, int reps) => WorkoutRecord(
          id: id,
          dateISO: day,
          routineName: 'Treino $id',
          setsCompleted: [reps],
          totalReps: reps,
          durationSec: 60,
          bodyPart: 'queixo',
        );

    final sunday = workout('domingo', '2021-01-03', 55);
    final monday = workout('segunda', '2021-01-04', 55);
    final next = workout('quarta', '2021-01-06', 45);
    expect(
      PushUpChallenge.bestRecordedWeek([
        monday,
        sunday,
        next,
      ], today: DateTime(2021, 1, 4)),
      55,
    );
    expect(
      PushUpChallenge.bestRecordedWeek([
        workout('ano anterior', '2020-12-31', 45),
        sunday,
        workout('data inválida', '2021-02-30', 90),
        workout('zero', '2021-01-03', 0),
      ], today: DateTime(2021, 3, 1)),
      100,
    );

    final history = [monday, sunday];
    final storage = StorageService();
    final state = TrainingState(
      history: history,
      natalDone: {'5_manha': true},
      gamification: GamificationState(xp: 20),
    );
    final card = find.byKey(const ValueKey(PushUpChallenge.hundredWeekId));
    final claim = find.descendant(
      of: card,
      matching: find.widgetWithText(OutlinedButton, 'Concluir desafio'),
    );
    Future<void> showChallenge() async {
      await showHome(tester);
      await tester.scrollUntilVisible(find.text('Desafios pessoais'), 220);
      await tap(tester, find.text('Desafios pessoais'));
      await tester.scrollUntilVisible(card, 200);
    }

    await storage.saveTrainingState(state);
    await showChallenge();
    expect(find.text('Melhor semana: 55 flexões · Meta: 100'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(claim).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());

    history.add(next);
    await storage.saveTrainingState(state);
    await showChallenge();
    expect(find.text('Melhor semana: 100 flexões · Meta: 100'), findsOneWidget);
    final claimOnce = tester.widget<OutlinedButton>(claim).onPressed!;
    claimOnce();
    claimOnce();
    await tester.pumpAndSettle();
    final saved = await storage.loadTrainingState();
    expect(saved.gamification.completedChallengeIds, {
      PushUpChallenge.hundredWeekId,
    });
    expect(saved.gamification.xp, 120);
    expect(saved.natalDone, {'5_manha': true});
    expect(
      find.descendant(of: card, matching: find.text('Concluído')),
      findsOneWidget,
    );
  });

  testWidgets('sequência confirma dias, restauro e eliminação antes de premiar',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    String day(int offset) => WorkoutAttribution.dayOf(
        DateTime(now.year, now.month, now.day + offset));
    WorkoutRecord workout(String id, int offset) => WorkoutRecord(
          id: id,
          dateISO: day(offset),
          routineName: 'Treino $id',
          setsCompleted: const [1],
          totalReps: 1,
          durationSec: 4,
          bodyPart: 'queixo',
        );
    final missing = workout('dia em falta', -3);
    final initial = [
      for (final offset in [-6, -5, -4, -2, -1, 0]) workout('$offset', offset),
      workout('segunda sessão de hoje', 0),
      workout('futuro', 1),
    ].reversed.toList();
    final storage = StorageService();
    final seed = TrainingState(
      history: initial,
      natalDone: {'5_manha': true},
      gamification: GamificationState(
        xp: 60,
        streak: 3,
        lastActivityDate: day(0),
      ),
    );

    final streakCard =
        find.byKey(const ValueKey(PushUpChallenge.sevenDayStreakId));
    final claim = find.descendant(
        of: streakCard,
        matching: find.widgetWithText(OutlinedButton, 'Concluir desafio'));
    Future<void> openChallenge({bool reload = false}) async {
      if (reload) await tester.pumpWidget(const SizedBox.shrink());
      await showHome(tester);
      await tester.scrollUntilVisible(find.text('Desafios pessoais'), 220);
      await tap(tester, find.text('Desafios pessoais'));
      await tester.scrollUntilVisible(streakCard, 180);
    }

    await storage.saveTrainingState(seed);
    await openChallenge();
    expect(find.text('Melhor sequência: 3 de 7 dias'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(claim).onPressed, isNull);
    expect(
      PushUpChallenge.longestRecordedStreak(
        [
          for (var offset = -5; offset <= 1; offset++)
            workout('$offset', offset)
        ],
        today: now,
      ),
      6,
    );

    final restored = TrainingBackup.merge(
        seed.history, TrainingBackup.decode(TrainingBackup.encode([missing])));
    expect(restored.added, 1);
    final ready = seed.copy();
    ready.history
      ..clear()
      ..addAll(restored.history);
    await storage.saveTrainingState(ready);
    await openChallenge(reload: true);
    expect(find.text('Melhor sequência: 7 de 7 dias'), findsOneWidget);
    final cachedClaim = tester.widget<OutlinedButton>(claim).onPressed!;
    expect((await storage.loadTrainingState()).gamification.xp, 60);

    await tap(tester, find.text('Progresso'));
    final row = find.text(missing.routineName);
    await tester.scrollUntilVisible(row, 220);
    final card = find.ancestor(of: row, matching: find.byType(Card));
    await tap(tester,
        find.descendant(of: card, matching: find.byTooltip('Eliminar treino')));
    await tap(tester, find.text('Eliminar'));
    cachedClaim(); // stale UI callback may still reach the serialized writer.
    await tester.pumpAndSettle();
    final without = await storage.loadTrainingState();
    expect(without.history.any((record) => record.id == missing.id), isFalse);
    expect(without.gamification.xp, 60);
    expect(without.gamification.completedChallengeIds, isEmpty);

    await storage.saveTrainingState(ready);
    await openChallenge(reload: true);
    await tap(tester, claim);
    final saved = await storage.loadTrainingState();
    expect(saved.gamification.completedChallengeIds,
        {PushUpChallenge.sevenDayStreakId});
    expect(saved.gamification.xp, 160);
    expect(saved.gamification.streak, 3);
    expect(saved.natalDone, {'5_manha': true});
    expect(find.descendant(of: streakCard, matching: find.text('Concluído')),
        findsOneWidget);
  });

  testWidgets('Explorador exige quatro apoios e não reaplica XP',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    final now = DateTime.now();
    final day = WorkoutAttribution.dayOf(now);
    WorkoutRecord row(String id, String? variant) => WorkoutRecord(
          id: id,
          dateISO: day,
          routineName: 'Treino',
          setsCompleted: const [1],
          totalReps: 1,
          durationSec: 4,
          bodyPart: 'queixo',
          attribution: variant == null
              ? null
              : WorkoutAttribution(
                  startedAtUtc: now.toUtc(),
                  localDay: day,
                  offsetMinutes: now.timeZoneOffset.inMinutes,
                  routineId: 'free',
                  targetSets: const [],
                  configuredMode: CountingMode.manual,
                  effectiveMode: EffectiveCountingMode.manual,
                  bodyPart: BodyPartTarget.queixo,
                  routineRestSeconds: 60,
                  variantId: variant,
                ),
        );
    final history = [
      row('1', 'wall'),
      row('2', 'wall'),
      row('3', null),
      row('4', 'future_support'),
    ];
    final state = TrainingState(
      history: history,
      natalDone: {'5_manha': true},
      gamification: GamificationState(xp: 10),
      foundation: FoundationEnrollment.create(now, false),
    );
    final explorer = find.text('Explorador de variantes');
    final button =
        find.byKey(const ValueKey(PushUpChallenge.variantExplorerId));
    Future<void> openChallenge() async {
      await showHome(tester);
      await tester.scrollUntilVisible(find.text('Desafios pessoais'), 220);
      await tap(tester, find.text('Desafios pessoais'));
      await tester.scrollUntilVisible(explorer, 220);
    }

    await storage.saveTrainingState(state);
    await openChallenge();
    expect(find.text('1 de 4 variantes praticadas'), findsOneWidget);
    final claim = find.descendant(
        of: button,
        matching: find.widgetWithText(OutlinedButton, 'Concluir desafio'));
    expect(tester.widget<OutlinedButton>(claim).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());

    history.addAll([row('5', 'incline'), row('6', 'knees'), row('7', 'floor')]);
    await storage.saveTrainingState(state);
    await openChallenge();
    expect(find.text('4 de 4 variantes praticadas'), findsOneWidget);
    expect((await storage.loadTrainingState()).gamification.xp, 10);
    await tap(tester, claim);
    final saved = await storage.loadTrainingState();
    expect(saved.gamification.completedChallengeIds,
        contains(PushUpChallenge.variantExplorerId));
    expect(saved.gamification.xp, 110);
    expect(saved.natalDone, {'5_manha': true});
    expect(saved.foundation!.completedCount, 0);
    expect(find.descendant(of: button, matching: find.text('Concluído')),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    // A previously granted badge survives even when its history was removed.
    saved.history.clear();
    await storage.saveTrainingState(saved);
    await openChallenge();
    expect(find.descendant(of: button, matching: find.text('Concluído')),
        findsOneWidget);
    expect((await storage.loadTrainingState()).gamification.xp, 110);
  });

  testWidgets('Planos inscreve, abre sessão e só avança após treino guardado',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_settings_v1': jsonEncode(AppSettings(
        cooldownMs: 300,
        vibrate: false,
        soundMode: SoundMode.mute,
      ).toJson()),
    });
    await showHome(tester);
    expect(find.text('Marcar fase'), findsNothing);
    await tap(tester, find.text('Inscrever-me'));
    await tap(tester, find.text('Escolher data'));
    await tap(tester, find.text('Meta reduzida'));

    final initial = (await StorageService().loadTrainingState()).foundation!;
    expect(initial.startDate, FoundationEnrollment.day(DateTime.now()));
    expect(initial.lighter, isTrue);
    expect(initial.completedCount, 0);
    expect(find.text('0 de 12 sessões concluídas'), findsOneWidget);

    await tap(tester, find.text('Ver calendário'));
    expect(find.textContaining('Sessão 1 ·'), findsOneWidget);
    await tap(tester, find.byTooltip('Fechar calendário'));
    await tap(tester, find.text('Treinar sessão'));
    expect(find.textContaining('Fundação Técnica · Sessão 1'), findsWidgets);
    await tap(tester, find.byType(DropdownButton<PushUpVariant>));
    await tap(tester, find.text('Na parede').last);

    final target = initial.nextRoutine()!.sets;
    for (var i = 0; i < target.length; i++) {
      for (var r = 0; r < target[i]; r++) {
        if (r != 0) {
          // HomeShell uses the real stopwatch for the touch cooldown.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 330)),
          );
        }
        await tap(tester, find.text('+1 flexão'));
      }
      if (i + 1 < target.length) {
        await tap(tester, find.text('Pular Pausa'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 330)),
        );
      }
    }
    final saved = await StorageService().loadTrainingState();
    expect(saved.history.single.totalReps, initial.nextRoutine()!.totalReps);
    expect(saved.history.single.attribution!.variantId, 'wall');
    expect(saved.foundation!.completedCount, 1);
    expect(saved.gamification.completedPlanIds, isEmpty);
    await tap(tester, find.text('Planos'));
    expect(find.text('1 de 12 sessões concluídas'), findsOneWidget);
    final trainButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Treinar sessão'));
    expect(trainButton.onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await showHome(tester);
    expect(find.text('1 de 12 sessões concluídas'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Planos edita, clona, ordena e arquiva sem apagar a rotina',
      (tester) async {
    setViewport(tester);
    SharedPreferences.setMockInitialValues({});
    await showHome(tester);

    Future<PushUpRoutine> stored(String name) async =>
        (await StorageService().loadRoutines())
            .firstWhere((r) => r.name == name);

    Future<void> menu(String name, String action) async {
      final options = find.byTooltip('Opções de $name');
      if (options.evaluate().isEmpty) {
        await tester.scrollUntilVisible(options, 200);
      }
      await tap(tester, options);
      await tap(tester, find.text(action));
    }

    await menu('Base Iniciante (24)', 'Duplicar');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nome da rotina'), 'Rotina A');
    await tap(tester, find.text('Guardar rotina'));

    final original = await stored('Base Iniciante (24)');
    final copied = await stored('Rotina A');
    expect(copied.id, isNot(original.id));
    expect(copied.sets, original.sets);

    await menu('Rotina A', 'Editar');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Séries (ex.: 8, 8, 8)'), '2, 3, 4');
    await tap(tester, find.text('Usar pausa das definições'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Pausas entre séries (opcional)'),
      '37, -',
    );
    await tap(tester, find.text('Guardar rotina'));
    final edited = await stored('Rotina A');
    expect(edited.id, copied.id);
    expect(edited.sets, [2, 3, 4]);
    expect(edited.restSeconds, 0);
    expect(edited.setRestSeconds, [37, null]);

    await menu('Rotina A', 'Mover para cima');
    expect((await StorageService().loadRoutines()).reversed.elementAt(1).id,
        copied.id);

    await menu('Rotina A', 'Arquivar');
    expect((await stored('Rotina A')).archived, isTrue);
    expect(find.byTooltip('Opções de Rotina A'), findsNothing);
    await tap(tester, find.text('Treino'));
    final dropdown = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(dropdown.items!.any((item) => item.value == copied.id), isFalse);
    await tap(tester, find.text('Planos'));
    final archived = find.text('Rotinas arquivadas (1)');
    await tester.scrollUntilVisible(archived, 190);
    await tap(tester, archived);
    await tap(tester, find.byTooltip('Restaurar Rotina A'));
    expect((await stored('Rotina A')).archived, isFalse);
    expect((await stored('Rotina A')).setRestSeconds, [37, null]);

    final card = find.ancestor(
      of: find.byTooltip('Opções de Rotina A'),
      matching: find.byType(Card),
    );
    await tap(
        tester, find.descendant(of: card, matching: find.text('Treinar')));
    await tap(tester, find.text('+1 flexão'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 630)),
    );
    await tester.tap(find.text('+1 flexão'));
    await tester.pump();
    expect(find.text('00:37'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
