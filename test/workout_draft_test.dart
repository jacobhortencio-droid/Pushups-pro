import 'dart:convert';

import 'package:flexoes_pro/models/workout_draft.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/workout_screen.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flexoes_pro/services/workout_draft_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = 'wk_0123456789abcdef0123456789abcdef';
const _original = PushUpRoutine(
  id: 'seasonal',
  name: 'Natal original',
  sets: [2, 3],
  restSeconds: 60,
  description: '',
  natalKey: '2026-12-25_manha',
);
const _edited = PushUpRoutine(
  id: 'seasonal',
  name: 'Natal editado',
  sets: [8, 9],
  restSeconds: 90,
  description: '',
  natalKey: '2026-12-25_manha',
);

WorkoutDraft _draft({bool finishing = false}) => WorkoutDraft(
      sessionId: _id,
      routine: _original,
      completedSets: const [2],
      currentReps: 1,
      elapsedSeconds: 20,
      savedAt: DateTime.utc(2026, 12, 5),
      restMs: finishing ? 0 : 15000,
      finishing: finishing,
    );

class _Clock {
  DateTime current = DateTime.utc(2026, 12, 5);

  DateTime now() => current;

  Future<void> forward(WidgetTester tester, Duration duration) async {
    current = current.add(duration);
    await tester.pump(duration);
  }
}

class _RestFeedback extends FeedbackService {
  int alerts = 0;

  @override
  Future<void> onRestFinished(AppSettings settings) async => alerts++;
}

typedef _Save = Future<void> Function(WorkoutDraft);

Future<void> _open(
  WidgetTester tester,
  _Clock clock, {
  PushUpRoutine initial = _original,
  required _Save onPersist,
  FeedbackService? feedback,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 1000);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  var activeRoutine = initial;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, update) => WorkoutScreen(
            activeRoutine: activeRoutine,
            routines: [initial],
            settings: AppSettings(vibrate: false, soundMode: SoundMode.mute),
            feedback: feedback ?? FeedbackService(),
            clock: clock.now,
            wallClock: clock.now,
            onPersistWorkout: onPersist,
            onSelectRoutine: (next) => update(() => activeRoutine = next),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('valida versão, impressão da rotina e sequência de séries', () {
    final roundTrip = WorkoutDraft.decode(_draft().encode());
    expect(roundTrip.sessionId, _id);
    expect(roundTrip.routine.natalKey, _original.natalKey);
    expect(roundTrip.totalReps, 3);
    expect(roundTrip.completedSets, [2]);
    expect(
        roundTrip.remainingRestAt(DateTime.utc(2026, 12, 5, 0, 0, 5)), 10000);
    expect(roundTrip.remainingRestAt(DateTime.utc(2026, 12, 4)), 15000);
    expect(roundTrip.remainingRestAt(DateTime.utc(2026, 12, 6)), 0);

    final raw = jsonDecode(_draft().encode()) as Map<String, dynamic>;
    expect(
      () => WorkoutDraft.decode(jsonEncode({...raw, 'version': 99})),
      throwsFormatException,
    );
    expect(
      () => WorkoutDraft.decode(jsonEncode({...raw, 'fingerprint': 'bad'})),
      throwsFormatException,
    );
    expect(
      () => WorkoutDraft.decode(jsonEncode({
        ...raw,
        'completedSets': [3]
      })),
      throwsFormatException,
    );
    expect(
      () => WorkoutDraft.decode(jsonEncode({
        ...raw,
        'completedSets': [2, 3]
      })),
      throwsFormatException,
    );
  });

  test('v1 mantém o dia original conhecido mas não inventa os metadados', () {
    final raw = jsonDecode(_draft().encode()) as Map<String, dynamic>;
    raw['version'] = 1;
    raw.remove('legacyDay');
    raw.remove('generation');
    final legacy = WorkoutDraft.decode(jsonEncode(raw));
    expect(legacy.attribution, isNull);
    expect(legacy.dateISO, '2026-12-05');
    expect(legacy.generation, 0);
    expect(WorkoutDraft.decode(legacy.encode()).dateISO, legacy.dateISO);
  });

  test('as escritas são serializadas e um apagar final não é revertido',
      () async {
    final store = SharedPreferencesWorkoutDraftStore();
    await Future.wait(
        [store.save(_draft()), store.save(_draft(finishing: true))]);
    expect((await store.load())!.finishing, isTrue);
    await Future.wait([store.save(_draft()), store.clear()]);
    expect(await store.load(), isNull);
  });

  testWidgets('reinício restaura rotina original, séries e pausa restante',
      (tester) async {
    final clock = _Clock();
    final persisted = <WorkoutDraft>[];
    Future<void> save(WorkoutDraft draft) async => persisted.add(draft);

    await _open(tester, clock, onPersist: save);
    await _tap(tester, '+1 flexão');
    await clock.forward(tester, const Duration(milliseconds: 650));
    await _tap(tester, '+1 flexão');
    expect(find.text('TEMPO DE PAUSA'), findsOneWidget);
    final stored = await SharedPreferencesWorkoutDraftStore.instance.load();
    expect(stored!.completedSets, [2]);
    expect(stored.attribution?.targetSets, [2, 3]);
    await _close(tester);

    clock.current = clock.current.add(const Duration(seconds: 15));
    await _open(tester, clock, initial: _edited, onPersist: save);
    expect(find.text('Natal original · 2 flexões'), findsOneWidget);
    await _tap(tester, 'Retomar treino');
    expect(find.text('00:45'), findsOneWidget);
    expect(find.text('Próxima: Série 2 (3 flexões)'), findsOneWidget);
    await _tap(tester, 'Pular Pausa');
    await _tap(tester, '+1 flexão');
    await _tap(tester, 'Finalizar');
    expect(persisted.single.resultSets, [2, 1]);
    expect(persisted.single.totalReps, 3);
    expect(persisted.single.elapsedSeconds, 0);
    expect(persisted.single.sessionId, stored.sessionId);
    expect(
        persisted.single.attribution?.toJson(), stored.attribution?.toJson());
    expect(await SharedPreferencesWorkoutDraftStore.instance.load(), isNull);
    await _close(tester);
  });

  for (final timerRunsInBackground in [false, true]) {
    testWidgets(
        'retoma sincroniza o prazo sem repetir aviso: timer em fundo=$timerRunsInBackground',
        (tester) async {
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final clock = _Clock();
      final feedback = _RestFeedback();
      await _open(tester, clock, feedback: feedback, onPersist: (_) async {});
      await _tap(tester, '+1 flexão');
      await clock.forward(tester, const Duration(milliseconds: 650));
      await _tap(tester, '+1 flexão');
      expect(find.text('01:00'), findsOneWidget);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock.current = clock.current.add(const Duration(seconds: 12));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('00:48'), findsOneWidget);
      expect(feedback.alerts, 0);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock.current = clock.current.add(const Duration(seconds: 48));
      if (timerRunsInBackground) {
        await tester.pump(const Duration(seconds: 1));
      }
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('TEMPO DE PAUSA'), findsNothing);
      expect(feedback.alerts, 0);
      final draft = (await SharedPreferencesWorkoutDraftStore.instance.load())!;
      expect(draft.restMs, 0);
      expect(draft.completedSets, [2]);
      await _tap(tester, '+1 flexão');
      final resumed =
          (await SharedPreferencesWorkoutDraftStore.instance.load())!;
      expect(resumed.sessionId, draft.sessionId);
      expect(resumed.resultSets, [2, 1]);
      await _close(tester);
    });
  }

  testWidgets('fim de uma pausa em primeiro plano avisa exatamente uma vez',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final clock = _Clock();
    final feedback = _RestFeedback();
    await _open(tester, clock, feedback: feedback, onPersist: (_) async {});
    await _tap(tester, '+1 flexão');
    await clock.forward(tester, const Duration(milliseconds: 650));
    await _tap(tester, '+1 flexão');

    await clock.forward(tester, const Duration(seconds: 59));
    expect(find.text('00:01'), findsOneWidget);
    expect(feedback.alerts, 0);
    await clock.forward(tester, const Duration(seconds: 1));
    expect(find.text('TEMPO DE PAUSA'), findsNothing);
    expect(feedback.alerts, 1);
    await clock.forward(tester, const Duration(seconds: 2));
    expect(feedback.alerts, 1);
    await _close(tester);
  });

  testWidgets('falha ao gravar mantém o rascunho final e repete o mesmo ID',
      (tester) async {
    final clock = _Clock();
    final attempts = <String>[];
    Future<void> save(WorkoutDraft draft) async {
      attempts.add(draft.sessionId);
      if (attempts.length == 1) throw StateError('falha simulada');
    }

    await _open(tester, clock, onPersist: save);
    await _tap(tester, '+1 flexão');
    await _tap(tester, 'Finalizar');
    expect(find.text('Não foi possível concluir a gravação'), findsOneWidget);
    final stored = await SharedPreferencesWorkoutDraftStore.instance.load();
    expect(stored!.finishing, isTrue);
    expect(stored.totalReps, 1);
    await _close(tester);

    await _open(tester, clock, onPersist: save);
    await _tap(tester, 'Concluir gravação');
    expect(attempts, [stored.sessionId, stored.sessionId]);
    expect(await SharedPreferencesWorkoutDraftStore.instance.load(), isNull);
    await _close(tester);
  });

  testWidgets('rascunho incompatível não é apagado sem confirmação',
      (tester) async {
    const key = SharedPreferencesWorkoutDraftStore.key;
    SharedPreferences.setMockInitialValues({key: '{"version":999}'});
    final clock = _Clock();
    await _open(tester, clock, onPersist: (_) async {});
    expect(find.text('Rascunho incompatível'), findsOneWidget);
    expect(find.text('+1 flexão'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString(key), isNotNull);
    await _tap(tester, 'Descartar rascunho');
    await _tap(tester, 'Continuar treino');
    expect(find.text('Rascunho incompatível'), findsOneWidget);
    await _tap(tester, 'Descartar rascunho');
    await _tap(tester, 'Descartar');
    expect(find.text('+1 flexão'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString(key), isNull);
    await _close(tester);
  });
}
