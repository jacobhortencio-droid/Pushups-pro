import 'dart:convert';

import 'package:flexoes_pro/models/workout_draft.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/workout_draft_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/main.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('abre o shell principal do Flexões Pro', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();

    expect(find.text('Flexões Pro'), findsOneWidget);
    expect(find.text('Treinar'), findsOneWidget);
    expect(
      find.textContaining('Ainda não há treinos neste período'),
      findsOneWidget,
    );
    expect(find.text('Hidratação'), findsNothing);
  });

  testWidgets('primeiro treino manual em ecrã compacto e retoma prioritária',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> open(String action) async {
      await tester.pumpWidget(const FlexoesProApp());
      await tester.pumpAndSettle();
      final start = find.text(action);
      expect(start.hitTestable(), findsOneWidget);
      await tester.tap(start);
      await tester.pumpAndSettle();
    }

    await open('Treinar');
    expect(find.text('A primeira flexão'), findsOneWidget);
    final manual = find.text('Contar por toque');
    await tester.ensureVisible(manual);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(find.text('A primeira flexão'), findsNothing);
    expect(await SharedPreferencesWorkoutDraftStore.instance.load(), isNull);
    expect((await StorageService().loadTrainingState()).history, isEmpty);

    final prompt = find.text(AppSettings().bodyPart.instruction).hitTestable();
    expect(prompt, findsOneWidget);
    await tester.tap(prompt);
    await tester.pumpAndSettle();
    expect(
        (await SharedPreferencesWorkoutDraftStore.instance.load())?.totalReps,
        1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    await open('Retomar treino');
    expect(find.text('A primeira flexão'), findsNothing);
    expect(find.text('Treino por terminar'), findsNothing);
    expect(find.text('+1 flexão'), findsOneWidget);
    expect(
        (await SharedPreferencesWorkoutDraftStore.instance.load())?.totalReps,
        1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Hoje abre revisão de rascunho inválido sem o alterar',
      (tester) async {
    const key = SharedPreferencesWorkoutDraftStore.key;
    const invalid = '{"rascunho":"não reconhecido"}';
    SharedPreferences.setMockInitialValues({key: invalid});
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    final check = find.text('Verificar treino');
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();

    expect(find.text('Rascunho incompatível'), findsOneWidget);
    expect(find.text('A primeira flexão'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString(key), invalid);
    expect((await StorageService().loadTrainingState()).history, isEmpty);
  });

  testWidgets('Hoje não confirma por si uma gravação pendente', (tester) async {
    const key = SharedPreferencesWorkoutDraftStore.key;
    final draft = WorkoutDraft(
      sessionId: 'wk_aaaa0000aaaa0000aaaa0000aaaa0000',
      routine: kDefaultRoutines.firstWhere((routine) => routine.id == 'free'),
      completedSets: const [],
      currentReps: 4,
      elapsedSeconds: 20,
      savedAt: DateTime.utc(2026, 12, 5),
      restMs: 0,
      finishing: true,
    );
    SharedPreferences.setMockInitialValues({key: draft.encode()});
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    final check = find.text('Verificar treino');
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();

    expect((await StorageService().loadTrainingState()).history, isEmpty);
    expect(
        (await SharedPreferences.getInstance()).getString(key), draft.encode());
    await tester.tap(find.text('Concluir gravação'));
    await tester.pumpAndSettle();

    expect((await StorageService().loadTrainingState()).history.single.id,
        draft.sessionId);
    expect(await SharedPreferencesWorkoutDraftStore.instance.load(), isNull);
  });

  testWidgets('resumo cabe num ecrã pequeno com letra a 200%', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('resumo soma só treinos dos últimos sete dias de calendário',
      (tester) async {
    final now = DateTime.now();
    WorkoutRecord record(String id, int offset, int reps) => WorkoutRecord(
          id: id,
          dateISO: DateTime(now.year, now.month, now.day + offset)
              .toIso8601String()
              .substring(0, 10),
          routineName: 'Treino',
          setsCompleted: [reps],
          totalReps: reps,
          durationSec: 10,
          bodyPart: 'chest',
        );
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_history_v1': jsonEncode([
        record('today', 0, 4).toJson(),
        record('today2', 0, 3).toJson(),
        record('oldest', -6, 5).toJson(),
        record('old', -7, 90).toJson(),
        record('future', 1, 120).toJson(),
      ]),
    });
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    expect(find.text('Volume acumulado · 12 repetições'), findsOneWidget);
  });

  testWidgets('trocar de separador não apaga um treino iniciado',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    final navigation = find.byType(NavigationBar);
    await tester.tap(find.descendant(
        of: navigation, matching: find.byIcon(Icons.touch_app)));
    await tester.pumpAndSettle();

    final add = find.text('+1 flexão');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    await tester.tap(find.descendant(
        of: navigation, matching: find.byIcon(Icons.space_dashboard_outlined)));
    await tester.pumpAndSettle();
    final resume = find.text('Continuar treino');
    await tester.ensureVisible(resume);
    await tester.pumpAndSettle();
    await tester.tap(resume);
    await tester.pumpAndSettle();
    final finish = find.text('Finalizar');
    await tester.ensureVisible(finish);
    await tester.tap(finish);
    await tester.pumpAndSettle();

    final state = await StorageService().loadTrainingState();
    expect(state.history.single.totalReps, 1);
    expect(state.history.single.id, startsWith('wk_'));
  });
  testWidgets('reabre treino guardado depois de reconstruir a aplicação',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> openWorkout() async {
      await tester.pumpWidget(const FlexoesProApp());
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.touch_app),
      ));
      await tester.pumpAndSettle();
    }

    await openWorkout();
    final add = find.text('+1 flexão');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    await openWorkout();
    expect(find.text('Retomar treino'), findsOneWidget);
    await tester.tap(find.text('Retomar treino'));
    await tester.pumpAndSettle();
    final finish = find.text('Finalizar');
    await tester.ensureVisible(finish);
    await tester.tap(finish);
    await tester.pumpAndSettle();

    final state = await StorageService().loadTrainingState();
    expect(state.history.single.totalReps, 1);
    expect(state.history.single.setsCompleted, [1]);
  });

  testWidgets('Ajustes ficam no menu e voltar repõe a navegação principal',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes').last);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Ajustes'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('Treinar'), findsOneWidget);
  });
}
