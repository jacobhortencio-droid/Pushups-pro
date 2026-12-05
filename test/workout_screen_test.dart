import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/workout_screen.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Finish = ({List<int> sets, int total, int duration});

class _Workout {
  _Workout(this.tester);

  final WidgetTester tester;
  final finishes = <_Finish>[];
  DateTime now = DateTime.utc(2026, 12, 5);

  Future<void> show(List<int> sets) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final routine = PushUpRoutine(
      id: 'test',
      name: 'Rotina de teste',
      sets: sets,
      restSeconds: 60,
      description: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutScreen(
            activeRoutine: routine,
            routines: [routine],
            settings: AppSettings(vibrate: false, soundMode: SoundMode.mute),
            feedback: FeedbackService(),
            onSelectRoutine: (_) {},
            onFinishWorkout: (sets, total, duration) =>
                finishes.add((sets: sets, total: total, duration: duration)),
            clock: () => now,
          ),
        ),
      ),
    );
  }

  Future<void> tap(String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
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
  testWidgets('a última série automática é guardada exatamente uma vez', (
    tester,
  ) async {
    final workout = _Workout(tester);
    await workout.show([1, 1]);
    await workout.tap('+1 flexão');
    expect(workout.finishes, isEmpty);
    expect(find.text('TEMPO DE PAUSA'), findsOneWidget);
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

  testWidgets('arrastar pela área manual não conta como flexão',
      (tester) async {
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
}
