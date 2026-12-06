import 'dart:convert';

import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/preference_backup.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/training_backup_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const onDevice = PushUpRoutine(
  id: 'custom_same',
  name: 'Rotina local',
  sets: [2],
  restSeconds: 0,
  description: '',
  isCustom: true,
);

const inFile = PushUpRoutine(
  id: 'custom_same',
  name: 'Rotina externa',
  sets: [5],
  restSeconds: 0,
  description: '',
  isCustom: true,
);

const addition = PushUpRoutine(
  id: 'custom_new',
  name: 'Rotina adicional',
  sets: [9],
  restSeconds: 80,
  description: '',
  isCustom: true,
);

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> setup(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 1280);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester
      .pumpWidget(const MaterialApp(home: HomeShell(decodeBackupInline: true)));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Mais opções'));
  await tester.pumpAndSettle();
  await tapText(tester, 'Ajustes');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'Ajustes permitem rejeitar a importação, escolher secções e exportar novo ficheiro',
      (tester) async {
    final storage = StorageService();
    await storage.saveRoutines([...kDefaultRoutines, onDevice]);
    await storage.saveTrainingState(TrainingState(
      history: const [
        WorkoutRecord(
            id: 'private-id',
            dateISO: '2026-12-05',
            routineName: 'Histórico privado',
            setsCompleted: [2],
            totalReps: 2,
            durationSec: 5,
            bodyPart: 'manual'),
      ],
      natalDone: {'secret-day': true},
      gamification: GamificationState(xp: 350),
    ));
    final file = PreferenceBackup.capture(
      AppSettings(countingMode: CountingMode.camera, vibrate: false),
      [inFile, addition],
    ).encode();
    Object? exportArgs;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(TrainingBackupFiles.channel,
        (call) async {
      if (call.method == 'import') return file;
      exportArgs = call.arguments;
      return true;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));
    await setup(tester);

    await tapText(tester, 'Importar JSON ou CSV antigo');
    expect(find.text('Prévia: definições e rotinas'), findsOneWidget);
    expect(find.textContaining('1 em conflito'), findsOneWidget);
    expect(find.textContaining('Local: Rotina local'), findsOneWidget);
    final apply = find.widgetWithText(FilledButton, 'Aplicar seleção');
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tapText(tester, 'Cancelar');
    expect((await storage.loadRoutines()).where((r) => r.isCustom).single.name,
        onDevice.name);

    await tapText(tester, 'Importar JSON ou CSV antigo');
    await tapText(tester, 'Adicionar rotinas novas (1)');
    await tapText(tester, 'Aplicar seleção');
    expect((await storage.loadSettings()).countingMode, CountingMode.manual);
    expect(
        (await storage.loadRoutines())
            .where((r) => r.isCustom)
            .map((r) => r.name),
        [onDevice.name, addition.name]);

    await tapText(tester, 'Importar JSON ou CSV antigo');
    await tapText(tester, 'Aplicar definições da cópia');
    await tapText(tester, 'Aplicar seleção');
    expect((await storage.loadSettings()).countingMode, CountingMode.camera);
    expect((await storage.loadSettings()).vibrate, isFalse);

    await tapText(tester, 'Exportar definições e rotinas');
    final args = exportArgs as Map;
    expect(args['kind'], 'preferences');
    final exported = PreferenceBackup.decode(args['content'] as String);
    expect(exported.settings.countingMode, CountingMode.camera);
    expect(
        exported.routines.map((r) => r.name), [onDevice.name, addition.name]);
    expect((args['content'] as String), isNot(contains('private-id')));
    final state = await storage.loadTrainingState();
    expect(state.gamification.xp, 350);
    expect(state.history.single.id, 'private-id');
    expect(state.natalDone, {'secret-day': true});
  });

  testWidgets('ficheiro inválido revela erro sem alterar definições ou rotinas',
      (tester) async {
    final document =
        jsonDecode(PreferenceBackup.capture(AppSettings(), [addition]).encode())
            as Map;
    final file = jsonEncode({
      ...document,
      'settings': {'deviceId': 'não permitido'}
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        TrainingBackupFiles.channel, (_) async => file);
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));
    await setup(tester);
    await tapText(tester, 'Importar JSON ou CSV antigo');
    expect(find.textContaining('Ficheiro incompatível ou inválido'),
        findsOneWidget);
    expect((await StorageService().loadRoutines()).where((r) => r.isCustom),
        isEmpty);
    expect((await StorageService().loadSettings()).countingMode,
        CountingMode.manual);
  });

  testWidgets(
      'uma atualização concorrente torna a prévia antiga inoperável sem perder dados',
      (tester) async {
    final storage = StorageService();
    final file =
        PreferenceBackup.capture(AppSettings(vibrate: false), [addition])
            .encode();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        TrainingBackupFiles.channel, (_) async => file);
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));
    await setup(tester);
    await tapText(tester, 'Importar JSON ou CSV antigo');
    await tapText(tester, 'Aplicar definições da cópia');
    await storage.saveSettings(AppSettings(restSeconds: 120));
    await tapText(tester, 'Aplicar seleção');
    expect(find.textContaining('Os dados locais mudaram'), findsOneWidget);
    expect((await storage.loadSettings()).restSeconds, 120);
    expect((await storage.loadSettings()).vibrate, isTrue);
    expect((await storage.loadRoutines()).any((r) => r.isCustom), isFalse);
    await tapText(tester, 'Fechar');
    await tapText(tester, 'Importar JSON ou CSV antigo');
    expect(find.text('Pausa do treino livre: 120 s → 60 s'), findsOneWidget);
    await tapText(tester, 'Cancelar');
  });
}
