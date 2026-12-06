import 'dart:convert';

import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WorkoutRecord workout(String name) => WorkoutRecord(
        id: 'test',
        dateISO: '2026-12-05',
        routineName: name,
        setsCompleted: [2, 3],
        totalReps: 5,
        durationSec: 20,
        bodyPart: 'chest',
      );

  test('CSV mantém aspas e vírgulas no nome da rotina', () {
    final result =
        StorageService().buildCsv([workout('Treino, "A"')]).split('\n')[1];
    expect(result, '"2026-12-05","Treino, ""A""",5,"2+3",20,"chest"');
  });

  test('CSV trata nomes que começam por operadores como texto', () {
    final result =
        StorageService().buildCsv([workout('  + Flexões')]).split('\n')[1];
    expect(result, contains('"\'  + Flexões"'));
  });
  test('migra histórico, Natal e XP e mantém a cópia antiga desta versão',
      () async {
    final source = jsonEncode([workout('Treino').toJson()]);
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_history_v1': source,
      'flexoes_pro_natal_v1': '{"5_manha":true}',
      'flexoes_pro_gamification_v1': '{"xp":260,"completedPlanIds":["inicio"]}',
    });
    final storage = StorageService();
    final legacy = await storage.loadTrainingState();
    expect(legacy.history.single.totalReps, 5);
    expect(legacy.natalDone['5_manha'], isTrue);
    expect(legacy.gamification.xp, 260);
    expect(legacy.gamification.completedPlanIds, {'inicio'});
    expect(legacy.legacyRecoveryNeeded, isFalse);

    final next = legacy.copy();
    next.natalDone['5_manha'] = false;
    next.gamification.completeChallenge('estreia');
    await storage.saveTrainingState(next);
    final loaded = await storage.loadTrainingState();
    expect(loaded.history.single.totalReps, 5);
    expect(loaded.natalDone['5_manha'], isFalse);
    expect(loaded.gamification.xp, 360);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('flexoes_pro_history_v1'), source);
  });

  test('um registo inválido não oculta os outros e a origem é preservada',
      () async {
    final source = jsonEncode([
      workout('Legado').toJson(),
      {'erro': true}
    ]);
    SharedPreferences.setMockInitialValues({'flexoes_pro_history_v1': source});
    final storage = StorageService();
    final loaded = await storage.loadTrainingState();
    expect(loaded.history.single.routineName, 'Legado');
    expect(loaded.legacyRecoveryNeeded, isTrue);
    await storage.saveTrainingState(loaded);
    expect((await storage.loadTrainingState()).legacyRecoveryNeeded, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('flexoes_pro_history_v1'), source);
    await storage.clearLegacyTrainingState();
    expect(prefs.getString('flexoes_pro_history_v1'), isNull);
    expect((await storage.loadTrainingState()).history, hasLength(1));
  });

  test('um snapshot atual inválido não é substituído por dados antigos',
      () async {
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_training_state_v2': '{"version":9}',
      'flexoes_pro_history_v1': jsonEncode([workout('Antigo').toJson()]),
    });
    await expectLater(
      StorageService().loadTrainingState(),
      throwsA(isA<FormatException>()),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('flexoes_pro_training_state_v2'), '{"version":9}');
  });

  test('preserva campos válidos e dá limites seguros às definições', () async {
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_settings_v1': jsonEncode({
        'countingMode': 'camera',
        'soundMode': 'voice',
        'vibrate': false,
        'keepScreenOn': 'inválido',
        'restSeconds': 700,
        'cooldownMs': -1,
      }),
    });
    final settings = await StorageService().loadSettings();
    expect(settings.countingMode, CountingMode.camera);
    expect(settings.keepScreenOn, isTrue);
    expect(settings.vibrate, isFalse);
    expect(settings.soundMode, SoundMode.beep);
    expect(settings.restSeconds, 180);
    expect(settings.cooldownMs, 300);
  });

  test('guarda instantâneos em sequência e a última alteração prevalece',
      () async {
    SharedPreferences.setMockInitialValues({});
    final service = StorageService();
    final settings = AppSettings(restSeconds: 70);
    final first = service.saveSettings(settings);
    settings.restSeconds = 85;
    final second = service.saveSettings(settings);
    settings.restSeconds = 90;
    await Future.wait([first, second]);
    expect((await service.loadSettings()).restSeconds, 85);
  });

  test('ajusta pausa antiga sem alterar séries e mantém o treino livre herdado',
      () async {
    final rows = [
      const PushUpRoutine(
          id: 'a',
          name: 'A',
          sets: [4, 7],
          restSeconds: 601,
          description: 'Anterior',
          isCustom: true),
      const PushUpRoutine(
          id: 'free',
          name: 'Livre',
          sets: [],
          restSeconds: 60,
          description: 'Antigo'),
    ];
    SharedPreferences.setMockInitialValues({
      'flexoes_pro_routines_v1':
          jsonEncode(rows.map((r) => r.toJson()).toList()),
    });
    final loaded = await StorageService().loadRoutines();
    expect(loaded.first.restSeconds, 600);
    expect(loaded.first.sets, [4, 7]);
    expect(loaded.last.restSeconds, 0);
  });
}
