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
}
