import 'dart:convert';

import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/storage_service.dart';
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
