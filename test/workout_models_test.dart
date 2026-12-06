import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/core/workout/touch_counter_controller.dart';

void main() {
  group('PushUpRoutine', () {
    test('calcula o volume total das séries', () {
      const routine = PushUpRoutine(
        id: 'test',
        name: 'Teste',
        sets: [10, 12, 8],
        restSeconds: 60,
        description: 'Rotina de teste',
      );
      expect(routine.totalReps, 30);
    });
  });

  group('AppSettings', () {
    test('mantém configurações ao serializar e restaurar', () {
      final settings =
          AppSettings(cooldownMs: 900, restSeconds: 75, vibrate: false);
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.cooldownMs, 900);
      expect(restored.restSeconds, 75);
      expect(restored.vibrate, isFalse);
    });
  });

  group('TouchCounterController', () {
    test('bloqueia toques dentro do cooldown configurado', () {
      final counter = TouchCounterController(cooldownMs: 600);
      final start = DateTime(2026, 12, 3, 8, 0, 0);
      expect(counter.tryRegister(at: start), isTrue);
      expect(
          counter.tryRegister(at: start.add(const Duration(milliseconds: 599))),
          isFalse);
      expect(
          counter.tryRegister(at: start.add(const Duration(milliseconds: 600))),
          isTrue);
    });

    test('reset permite uma nova contagem imediata', () {
      final counter = TouchCounterController(cooldownMs: 1000);
      final start = DateTime(2026, 12, 3, 8, 0, 0);
      counter.tryRegister(at: start);
      counter.reset();
      expect(
          counter.tryRegister(at: start.add(const Duration(milliseconds: 10))),
          isTrue);
    });
  });

  group('GamificationState', () {
    test(
        'dias anteriores e repetição não retrocedem a sequência nem acumulam XP',
        () {
      final state = GamificationState();
      state.registerWorkoutDay('2026-10-24');
      state.registerWorkoutDay(
          '2026-10-25'); // Aritmética de calendário; não 23 h locais.
      state.registerWorkoutDay('2026-10-24');
      state.registerWorkoutDay('2026-02-31');
      state.registerWorkoutDay('2026-10-25');
      expect(state.xp, 20);
      expect(state.streak, 2);
      expect(state.lastActivityDate, '2026-10-25');
    });

    test('atribui XP e sobe de nível ao concluir fases', () {
      final state = GamificationState();
      state.completePlan('foundation');
      expect(state.xp, 250);
      expect(state.level, 2);
      expect(state.completedCount, 1);
    });

    test('não duplica XP ao concluir a mesma conquista', () {
      final state = GamificationState();
      state.completeChallenge('seven_day_streak');
      state.completeChallenge('seven_day_streak');
      expect(state.xp, 100);
    });

    test('mantém sequência em dias consecutivos', () {
      final state = GamificationState();
      state.registerWorkout(DateTime(2026, 12, 3));
      state.registerWorkout(DateTime(2026, 12, 4));
      expect(state.streak, 2);
      expect(state.xp, 20);
    });
  });
}
