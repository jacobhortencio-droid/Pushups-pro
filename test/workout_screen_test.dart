import 'dart:ui' show SemanticsAction;

import 'package:flexoes_pro/core/workout/push_up_pose_counter.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/workout_screen.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';

typedef _Finish = ({List<int> sets, int total, int duration});

class _Workout {
  _Workout(this.tester);

  final WidgetTester tester;
  final finishes = <_Finish>[];
  DateTime now = DateTime.utc(2026, 12, 5);

  final poseCallbacks = <ValueChanged<PushUpPoseResult>>[];

  Future<void> show(
    List<int> sets, {
    CountingMode countingMode = CountingMode.manual,
    int routineRestSeconds = 60,
    int defaultRestSeconds = 60,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final routine = PushUpRoutine(
      id: 'test',
      name: 'Rotina de teste',
      sets: sets,
      restSeconds: routineRestSeconds,
      description: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutScreen(
            activeRoutine: routine,
            routines: [routine],
            settings: AppSettings(
              countingMode: countingMode,
              restSeconds: defaultRestSeconds,
              vibrate: false,
              soundMode: SoundMode.mute,
            ),
            feedback: FeedbackService(),
            onSelectRoutine: (_) {},
            onFinishWorkout: (sets, total, duration) =>
                finishes.add((sets: sets, total: total, duration: duration)),
            clock: () => now,
            cameraBuilder: (callback, progress, paused) {
              if (poseCallbacks.isEmpty || poseCallbacks.last != callback) {
                poseCallbacks.add(callback);
              }
              return paused ??
                  Scaffold(
                    body: Builder(
                      builder: (context) => Column(children: [
                        Text(
                            'Teste: ${progress.setNumber}/${progress.setCount} · ${progress.accepted}/${progress.target}'),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Sair da câmara de teste'),
                        ),
                      ]),
                    ),
                  );
            },
          ),
        ),
      ),
    );
  }

  Future<void> tap(String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
  }

  void cameraRep({int route = 0, bool completed = true}) {
    poseCallbacks[route](
      PushUpPoseResult(
        phase: PushUpPhase.top,
        confidence: .9,
        repCompleted: completed,
        message: 'Teste',
      ),
    );
  }

  Future<void> advance(Duration duration) async {
    now = now.add(duration);
    await tester.pump(duration);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  testWidgets('contador anuncia um controlo com valor e uma ação de toque',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final workout = _Workout(tester);
      await workout.show([2, 2]);
      final counter = find.bySemanticsLabel('Contar uma flexão');
      expect(counter, findsOneWidget);
      final node = tester.getSemantics(counter);
      expect(node.getSemanticsData().value, '0 flexões nesta série');
      expect(node.getSemanticsData().hint, contains('Meta da série: 2'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(find.bySemanticsLabel('Progresso da série'), findsNothing);

      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(tester.getSemantics(counter).getSemanticsData().value,
          '1 flexão nesta série');
      await workout.advance(const Duration(seconds: 1));
      final updated = tester.getSemantics(counter);
      final owner = updated.owner!;
      owner.performAction(updated.id, SemanticsAction.tap);
      await tester.pump();

      expect(find.text('TEMPO DE PAUSA'), findsOneWidget);
      var accessibleCounter = false;
      bool check(SemanticsNode parent) {
        if (parent.getSemanticsData().label == 'Contar uma flexão') {
          accessibleCounter = true;
        }
        parent.visitChildren(check);
        return true;
      }

      check(owner.rootSemanticsNode!);
      expect(accessibleCounter, isFalse);
      expect(find.bySemanticsLabel('Tempo de pausa'), findsOneWidget);
      expect(workout.finishes, isEmpty);
      await workout.close();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a última série automática é guardada exatamente uma vez', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([1, 1]);
    await workout.tap('+1 flexão');
    expect(workout.finishes, isEmpty);
    expect(find.text('TEMPO DE PAUSA'), findsOneWidget);
    expect(find.text('Série 1 concluída'), findsOneWidget);
    final rail = find.byKey(const ValueKey('completed-series-rail'));
    expect(tester.widget<TweenAnimationBuilder<double>>(rail).duration,
        const Duration(milliseconds: 300));
    await workout.advance(const Duration(seconds: 4));
    await workout.tap('Pular Pausa');
    await workout.tap('+1 flexão');

    expect(workout.finishes, hasLength(1));
    final result = workout.finishes.single;
    expect(result.sets, [1, 1]);
    expect(result.total, 2);
    expect(result.duration, 4);
    await workout.close();
  });

  testWidgets(
    'guardar série parcial mede o instante real e respeita cooldown',
    (tester) async {
      final workout = _Workout(tester);
      await workout.show([3]);
      await workout.tap('+1 flexão');
      await workout.tap('+1 flexão'); // suppressed by cooldown
      await workout.advance(const Duration(milliseconds: 650));
      await workout.tap('+1 flexão');
      // Move only the injected clock: the one-second UI tick has not run yet.
      workout.now = workout.now.add(const Duration(milliseconds: 650));
      await workout.tap('Finalizar');

      expect(workout.finishes, hasLength(1));
      final result = workout.finishes.single;
      expect(result.sets, [2]);
      expect(result.total, 2);
      expect(result.duration, 1);
      await workout.close();
    },
  );

  testWidgets(
      'a pausa manual não celebra série incompleta e respeita motion reduzido',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final workout = _Workout(tester);
    await workout.show([2, 2]);
    await workout.tap('+1 flexão');
    await workout.tap('Pausa');
    expect(find.text('Série 1 concluída'), findsNothing);
    await workout.tap('Pular Pausa');
    await workout.advance(const Duration(milliseconds: 650));
    await workout.tap('+1 flexão');
    expect(find.text('Série 1 concluída'), findsOneWidget);
    final rail = find.byKey(const ValueKey('completed-series-rail'));
    expect(tester.widget<TweenAnimationBuilder<double>>(rail).duration,
        Duration.zero);
    await workout.close();
  });

  testWidgets('ajustes de pausa alteram o prazo e não apenas o texto', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([1, 1]);
    await workout.tap('+1 flexão');
    await workout.tap('+15s');
    expect(find.text('01:15'), findsOneWidget);
    await workout.advance(const Duration(seconds: 1));
    expect(find.text('01:14'), findsOneWidget);
    await workout.tap('-15s');
    expect(find.text('00:59'), findsOneWidget);
    await workout.advance(const Duration(seconds: 1));
    expect(find.text('00:58'), findsOneWidget);
    await workout.close();
  });

  testWidgets('arrastar pela área manual não conta como flexão', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([1]);
    await tester.drag(find.text('Toque com o Queixo'), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(workout.finishes, isEmpty);

    await workout.tap('+1 flexão');
    expect(workout.finishes.single.sets, [1]);
    await workout.close();
  });

  testWidgets('reiniciar pede confirmação antes de descartar repetições', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([3]);
    await workout.tap('+1 flexão');
    await workout.tap('Reiniciar');
    await tester.pumpAndSettle();
    expect(find.text('Descartar treino em curso?'), findsOneWidget);
    await workout.tap('Continuar treino');
    await tester.pumpAndSettle();
    await workout.tap('Finalizar');
    expect(workout.finishes.single.sets, [1]);
    await workout.close();
  });

  testWidgets('preferência de câmara destaca a entrada sem a abrir sozinha', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([4], countingMode: CountingMode.camera);

    final camera = find.text('Contar com câmara');
    final manual = find.text('+1 flexão');
    expect(
      tester.getTopLeft(camera).dy,
      lessThan(tester.getTopLeft(manual).dy),
    );
    expect(workout.poseCallbacks, isEmpty);

    await workout.tap('+1 flexão');
    await workout.tap('Finalizar');
    expect(workout.finishes.single.total, 1);
    await workout.close();
  });

  testWidgets('trocar entre câmara e toque não duplica nem perde a série', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([6]);
    final camera = find.text('Contar com câmara');
    final manual = find.text('+1 flexão');
    expect(
      tester.getTopLeft(manual).dy,
      lessThan(tester.getTopLeft(camera).dy),
    );

    await workout.tap('+1 flexão');
    // Invoke the rendered action twice before the first rebuild to exercise
    // the same handler that can receive rapid taps on an opening route.
    final openCamera = tester
        .widget<OutlinedButton>(
          find.ancestor(
            of: camera,
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        )
        .onPressed!;
    openCamera();
    openCamera();
    await tester.pumpAndSettle();
    expect(workout.poseCallbacks, hasLength(1));
    workout.cameraRep(completed: false);
    await tester.pump();
    await workout.advance(const Duration(milliseconds: 450));
    workout.cameraRep();
    await tester.pump();

    await workout.tap('Sair da câmara de teste');
    await tester.pumpAndSettle();
    expect(camera, findsOneWidget);
    workout.cameraRep(); // An in-flight result from the closed route.
    await workout.tap('+1 flexão'); // Same movement just counted by camera.
    await workout.advance(const Duration(milliseconds: 300));
    await workout.tap('+1 flexão'); // Intentional next movement.
    await workout.tap('Finalizar');
    expect(workout.finishes.single.sets, [3]);
    await workout.close();
  });

  testWidgets(
      'câmara mostra a série real e permite desligar a retoma automática',
      (tester) async {
    final workout = _Workout(tester);
    await workout.show([3, 2], routineRestSeconds: 5);
    await workout.tap('+1 flexão');
    await workout.tap('Contar com câmara');
    await tester.pumpAndSettle();
    expect(find.text('Teste: 1/2 · 1/3'), findsOneWidget);
    workout.cameraRep(); // a mudança de origem ainda está protegida
    await tester.pump();
    expect(find.text('Teste: 1/2 · 1/3'), findsOneWidget);
    await workout.advance(const Duration(milliseconds: 400));
    workout.cameraRep();
    await tester.pump();
    expect(find.text('Teste: 1/2 · 2/3'), findsOneWidget);
    workout.cameraRep();
    await tester.pump();
    expect(find.text('Próxima série: 2 de 2 · 2 repetições'), findsOneWidget);
    expect(find.text('00:05'), findsOneWidget);
    expect(find.text('Série 1 concluída · 3 flexões'), findsOneWidget);
    await workout.tap('Retomar câmara automaticamente');
    workout.cameraRep(); // o último quadro da primeira série não passa na pausa
    await workout.advance(const Duration(seconds: 2));
    expect(find.text('00:03'), findsOneWidget);
    await workout.advance(const Duration(seconds: 3));
    expect(find.text('Pausa concluída'), findsOneWidget);
    expect(workout.poseCallbacks, hasLength(1));

    await workout.tap('Iniciar próxima série com câmara');
    expect(find.text('Teste: 2/2 · 0/2'), findsOneWidget);
    workout.cameraRep(); // resposta tardia do segmento anterior
    await tester.pump();
    expect(find.text('Teste: 2/2 · 0/2'), findsOneWidget);
    workout.cameraRep(route: 1);
    await tester.pump();
    expect(find.text('Teste: 2/2 · 1/2'), findsOneWidget);
    workout.cameraRep(route: 1);
    await tester.pumpAndSettle();
    expect(workout.finishes.single.sets, [3, 2]);
    expect(workout.finishes.single.total, 5);
    expect(find.text('Contar com câmara'), findsOneWidget);
    await workout.close();
  });

  testWidgets('dez flexões fecham uma série e a câmara retoma ao fim de 60 s',
      (tester) async {
    final workout = _Workout(tester);
    await workout.show([10, 10], countingMode: CountingMode.camera);
    await workout.tap('Contar com câmara');
    await tester.pumpAndSettle();
    for (var rep = 0; rep < 9; rep++) {
      workout.cameraRep();
    }
    await tester.pump();
    expect(find.text('Teste: 1/2 · 9/10'), findsOneWidget);
    expect(workout.finishes, isEmpty);
    workout.cameraRep(completed: false);
    workout.cameraRep();
    await tester.pump();
    expect(find.text('Série 1 concluída · 10 flexões'), findsOneWidget);
    expect(find.text('01:00'), findsOneWidget);
    expect(workout.finishes, isEmpty);
    workout.cameraRep();
    await workout.advance(const Duration(seconds: 59));
    expect(find.text('00:01'), findsOneWidget);
    expect(workout.poseCallbacks, hasLength(1));

    await workout.advance(const Duration(seconds: 1));
    expect(find.text('Teste: 2/2 · 0/10'), findsOneWidget);
    expect(workout.poseCallbacks, hasLength(2));
    workout.cameraRep();
    await tester.pump();
    expect(find.text('Teste: 2/2 · 0/10'), findsOneWidget);
    for (var rep = 0; rep < 10; rep++) {
      workout.cameraRep(route: 1);
    }
    workout.cameraRep(route: 1);
    await tester.pumpAndSettle();
    expect(workout.finishes.single.sets, [10, 10]);
    expect(workout.finishes.single.total, 20);
    expect(
        workout.poseCallbacks, hasLength(2)); // sem pausa após a última série
    await workout.close();
  });

  testWidgets('não retoma a câmara se o utilizador saiu durante a pausa',
      (tester) async {
    final workout = _Workout(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await workout.show([1, 1], routineRestSeconds: 5);
    await workout.tap('Contar com câmara');
    await tester.pumpAndSettle();
    workout.cameraRep();
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await workout.advance(const Duration(seconds: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await workout.advance(const Duration(seconds: 2));
    expect(workout.poseCallbacks, hasLength(1));
    expect(find.text('Pausa concluída'), findsOneWidget);
    await workout.tap('Iniciar próxima série com câmara');
    expect(workout.poseCallbacks, hasLength(2));
    await workout.close();
  });

  testWidgets('voltar ao modo manual cancela a retoma da câmara',
      (tester) async {
    final workout = _Workout(tester);
    await workout.show([1, 1], routineRestSeconds: 5);
    await workout.tap('Contar com câmara');
    await tester.pumpAndSettle();
    workout.cameraRep();
    await tester.pump();
    await workout.tap('Voltar ao treino manual');
    await tester.pumpAndSettle();
    await workout.advance(const Duration(seconds: 5));
    expect(workout.poseCallbacks, hasLength(1));
    expect(find.text('Contar com câmara'), findsOneWidget);
    await workout.tap('+1 flexão');
    expect(workout.finishes.single.sets, [1, 1]);
    await workout.close();
  });

  testWidgets('a pausa herdada é mostrada e usada no mesmo treino', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([1, 1], routineRestSeconds: 0, defaultRestSeconds: 75);
    expect(find.textContaining('Pausa: 75s'), findsOneWidget);
    await workout.tap('+1 flexão');
    expect(find.text('01:15'), findsOneWidget);
    await workout.close();
  });
}
